//! Eye contact and automatic framing for omarchy-broadcast, on the CPU.
//!
//! icontact finds the face and turns the eyes; omarchy-broadcast's own framing
//! rules move the crop; `scale` enlarges it.

#[path = "../omarchy-broadcast/crates/obc-module-maxine-ar/src/framing.rs"]
#[allow(dead_code)]
mod framing;
mod scale;
mod worker;

use std::path::Path;
use std::time::Instant;

use framing::{Framer, Framing, Rect};
use obc_module_sdk::{
    Apply, ChainRequest, Error, Frame, FrameKind, Group, Instance, LoadReport, Module, Op, Param,
    PixelFormat, ProbeReport, Role, Setting, SettingsDescription, StatusValue, serde_json,
};
use worker::{Job, Worker};

const EYE_CONTACT: &str = "eye-contact";
const AUTO_FRAME: &str = "auto-frame";
const STRENGTH_KEY: &str = "strength";
const FRAMING_KEY: &str = "framing";
const EYE_ENABLED: &str = "effect.eye_contact.enabled";
const AUTO_ENABLED: &str = "effect.auto_frame.enabled";
const RUNTIME: &str = "/usr/lib/libonnxruntime.so";

pub struct FaceEffects;

impl Module for FaceEffects {
    type Instance = Chain;

    fn init(_config: serde_json::Value) -> Result<Self, Error> {
        Ok(FaceEffects)
    }

    fn probe(&self) -> ProbeReport {
        [EYE_CONTACT, AUTO_FRAME]
            .into_iter()
            .fold(ProbeReport::new(), |report, stage| {
                if Path::new(RUNTIME).exists() {
                    report.available(stage)
                } else {
                    report.unavailable(stage, "ONNX Runtime not installed")
                }
            })
    }

    fn settings(&self) -> SettingsDescription {
        SettingsDescription::new()
            .group(
                Group::new("eye_contact", "Eye contact")
                    .setting(
                        Setting::bool(EYE_ENABLED, "Eye contact", false)
                            .stage(EYE_CONTACT)
                            .role(Role::Enable)
                            .hint("switch"),
                    )
                    .setting(
                        Setting::int(
                            "effect.eye_contact.strength",
                            "Eye contact strength",
                            0,
                            100,
                            5,
                            (ec_vision::DEFAULT_STRENGTH * 100.0) as i64,
                        )
                        .unit("%")
                        .stage(EYE_CONTACT)
                        .key(STRENGTH_KEY)
                        .apply(Apply::Live)
                        .enabled_when(EYE_ENABLED, Op::Eq, true)
                        .disabled_reason("Turn on eye contact to change this")
                        .hint("slider"),
                    ),
            )
            .group(
                Group::new("auto_frame", "Auto-framing")
                    .setting(
                        Setting::bool(AUTO_ENABLED, "Auto-framing", false)
                            .stage(AUTO_FRAME)
                            .role(Role::Enable)
                            .hint("switch"),
                    )
                    .setting(
                        Setting::enumeration(
                            "effect.auto_frame.framing",
                            "Framing",
                            Framing::ALL.map(|f| (f.as_str(), f.label())),
                            Framing::Medium.as_str(),
                        )
                        .stage(AUTO_FRAME)
                        .key(FRAMING_KEY)
                        .apply(Apply::Live)
                        .enabled_when(AUTO_ENABLED, Op::Eq, true)
                        .disabled_reason("Turn on auto-framing to change this")
                        .hint("segmented"),
                    ),
            )
    }

    fn create_instance(&self) -> Result<Chain, Error> {
        Ok(Chain::default())
    }
}

/// What the last camera frame became, kept to answer a repeat.
struct Picture {
    frame: ec_core::Frame,
    /// `None`: the whole picture.
    crop: Option<Rect>,
}

#[derive(Default)]
pub struct Chain {
    size: (u32, u32),
    worker: Option<Worker>,
    strength: f32,
    framer: Option<Framer>,
    last: Option<Picture>,
    clock: Option<Instant>,
}

fn failed(e: impl std::fmt::Display) -> Error {
    Error::failed(e.to_string())
}

fn strength(value: obc_module_sdk::Value<'_>) -> Option<f32> {
    value.as_int().map(|v| v.clamp(0, 100) as f32 / 100.0)
}

fn framing_of(value: obc_module_sdk::Value<'_>) -> Option<Framing> {
    value.as_str().and_then(Framing::parse)
}

/// Copies rows of `row` bytes between planes of different pitch.
fn copy_rows(src: &[u8], src_pitch: usize, dst: &mut [u8], dst_pitch: usize, row: usize) {
    for (s, d) in src.chunks(src_pitch).zip(dst.chunks_mut(dst_pitch)) {
        d[..row].copy_from_slice(&s[..row]);
    }
}

fn pitch(frame: &Frame<'_>, plane: usize) -> usize {
    frame.plane(plane).map_or(0, |p| p.pitch as usize)
}

impl Chain {
    fn check(&self, frame: &Frame<'_>) -> Result<(), Error> {
        if frame.kind() != FrameKind::Host || frame.format() != PixelFormat::Nv12 {
            return Err(Error::unsupported(
                "the face effects run on host NV12 frames",
            ));
        }
        if (frame.width(), frame.height()) != self.size {
            return Err(Error::invalid("the frame is not of the loaded size"));
        }
        Ok(())
    }

    /// A copy of the host's frame.
    fn copy(&self, input: &Frame<'_>) -> Result<ec_core::Frame, Error> {
        let (w, h) = (self.size.0 as usize, self.size.1 as usize);
        let mut data = vec![0; w * h * 3 / 2];
        let (luma, chroma) = data.split_at_mut(w * h);
        for (i, dst) in [luma, chroma].into_iter().enumerate() {
            // SAFETY: the host owns the frame for the call, and the output is not borrowed yet.
            let src = unsafe { input.host_plane(i) }?;
            copy_rows(src, pitch(input, i), dst, w, w);
        }
        let nv12 = ec_core::PixelFormat::Nv12;
        ec_core::Frame::new(self.size.0, self.size.1, nv12, data, 0).map_err(failed)
    }

    /// Takes the pictures the worker has finished, waiting while more than `behind` are not.
    fn collect(&mut self, behind: usize) -> Result<(), Error> {
        let worker = self
            .worker
            .as_mut()
            .ok_or_else(|| Error::state("nothing is loaded"))?;
        while let Some(done) = worker.finished(behind).map_err(failed)? {
            let crop = self.framer.as_mut().and_then(|framer| {
                let crop = framer.update(done.time, done.face.as_ref());
                (!framer.is_full()).then_some(crop)
            });
            self.last = Some(Picture {
                frame: done.frame,
                crop,
            });
        }
        Ok(())
    }
}

impl Instance for Chain {
    fn load(&mut self, req: &ChainRequest<'_>) -> Result<LoadReport, Error> {
        let start = Instant::now();
        if req.input_kind() != FrameKind::Host
            || req.input_format() != PixelFormat::Nv12
            || req.output_format() != PixelFormat::Nv12
            || req.input_size() != req.output_size()
        {
            return Err(Error::unsupported(
                "the face effects run on host NV12 frames and keep their size",
            ));
        }
        let size = req.input_size();
        let param = |stage, key| req.param(stage, key);
        // Before anything is replaced: a switch that fails leaves the running chain as it was.
        let worker = Worker::new(req.has_stage(EYE_CONTACT)).map_err(failed)?;
        let framing = param(AUTO_FRAME, FRAMING_KEY).and_then(framing_of);
        let framer = req.has_stage(AUTO_FRAME).then(|| {
            let mut framer = self
                .framer
                .take()
                .filter(|_| self.size == size)
                .unwrap_or_else(|| Framer::new(size.0, size.1, Framing::Medium));
            if let Some(f) = framing {
                framer.set_framing(f);
            }
            framer
        });
        *self = Chain {
            size,
            worker: Some(worker),
            strength: param(EYE_CONTACT, STRENGTH_KEY)
                .and_then(strength)
                .or(self.clock.map(|_| self.strength))
                .unwrap_or(ec_vision::DEFAULT_STRENGTH),
            framer,
            last: None,
            clock: self.clock.or(Some(start)),
        };
        Ok(LoadReport::new(start.elapsed().as_secs_f32() * 1000.0))
    }

    fn process(
        &mut self,
        input: &Frame<'_>,
        output: &Frame<'_>,
        live: &[Param<'_>],
    ) -> Result<(), Error> {
        self.check(input)?;
        self.check(output)?;
        if let Some(s) = Param::find(live, EYE_CONTACT, STRENGTH_KEY).and_then(strength) {
            self.strength = s;
        }
        if let (Some(framer), Some(f)) = (
            &mut self.framer,
            Param::find(live, AUTO_FRAME, FRAMING_KEY).and_then(framing_of),
        ) {
            framer.set_framing(f);
        }
        if input.is_new_source() {
            self.reset_temporal()?;
        }
        if !input.is_repeat() || self.last.is_none() {
            let time = match input.pts_ns() {
                Some(ns) => ns as f64 / 1e9,
                None => self.clock.map_or(0.0, |c| c.elapsed().as_secs_f64()),
            };
            let job = Job {
                frame: self.copy(input)?,
                time,
                strength: self.strength,
            };
            let worker = self
                .worker
                .as_mut()
                .ok_or_else(|| Error::state("nothing is loaded"))?;
            worker.start(job).map_err(failed)?;
        }
        // One picture behind the camera; only the first is waited for.
        self.collect(usize::from(self.last.is_some()))?;
        let picture = self
            .last
            .as_ref()
            .ok_or_else(|| Error::state("no picture"))?;
        let (w, h) = (self.size.0 as usize, self.size.1 as usize);
        // SAFETY: the host owns the output for the call, and no plane of the input is borrowed.
        let (luma, chroma) = unsafe { (output.host_plane_mut(0)?, output.host_plane_mut(1)?) };
        let (luma_pitch, chroma_pitch) = (pitch(output, 0), pitch(output, 1));
        match &picture.crop {
            Some(crop) => scale::nv12(
                picture.frame.data(),
                (w, h),
                crop,
                (luma, luma_pitch),
                (chroma, chroma_pitch),
            ),
            None => {
                let (y, uv) = picture.frame.data().split_at(w * h);
                copy_rows(y, w, luma, luma_pitch, w);
                copy_rows(uv, w, chroma, chroma_pitch, w);
            }
        }
        Ok(())
    }

    fn reset_temporal(&mut self) -> Result<Vec<String>, Error> {
        // What is in the works is of the old source.
        while self
            .worker
            .as_mut()
            .is_some_and(|w| matches!(w.finished(0), Ok(Some(_))))
        {}
        if let Some(w) = &mut self.worker {
            w.reset().map_err(failed)?;
        }
        if let Some(f) = &mut self.framer {
            f.reset();
        }
        self.last = None;
        Ok(Vec::new())
    }

    fn unload(&mut self) {
        *self = Chain::default();
    }

    fn status_values(&self) -> Vec<StatusValue> {
        self.framer
            .iter()
            .map(|f| StatusValue::new(AUTO_FRAME, "zoom", f.zoom()))
            .collect()
    }
}

obc_module_sdk::export_module!(FaceEffects);

#[cfg(test)]
mod tests;
