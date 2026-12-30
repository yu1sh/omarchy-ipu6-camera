use super::*;
use obc_module_sdk::Value;
use obc_module_sdk::abi::{
    OBC_FORMAT_NV12, OBC_FRAME_HOST, obc_chain_request, obc_frame, obc_plane,
};

const W: usize = 1920;
const H: usize = 1080;
const PITCH: usize = W + 128;

fn raw(buf: &mut [u8], pitch: usize) -> obc_frame {
    let mut f = obc_frame::empty();
    f.kind = OBC_FRAME_HOST;
    f.format = OBC_FORMAT_NV12;
    (f.width, f.height) = (W as u32, H as u32);
    f.n_planes = 2;
    for (i, offset) in [0, pitch * H].into_iter().enumerate() {
        f.planes[i] = obc_plane {
            ptr_or_fd: buf.as_mut_ptr() as u64,
            pitch: pitch as u64,
            offset: offset as u64,
        };
    }
    f
}

fn load(chain: &mut Chain, stages: &[&std::ffi::CStr]) {
    let ids: Vec<_> = stages.iter().map(|s| s.as_ptr()).collect();
    let mut r = obc_chain_request::empty();
    (r.stages, r.n_stages) = (ids.as_ptr(), ids.len() as _);
    (r.input_kind, r.input_format, r.output_format) =
        (OBC_FRAME_HOST, OBC_FORMAT_NV12, OBC_FORMAT_NV12);
    (r.input_width, r.input_height) = (W as u32, H as u32);
    (r.output_width, r.output_height) = (W as u32, H as u32);
    // SAFETY: everything the request points to outlives the call.
    let req = unsafe { ChainRequest::from_ptr(&r) }.unwrap();
    chain.load(&req).unwrap();
}

fn noise() -> Vec<u8> {
    (0..W * H * 3 / 2).map(|i| (i * 31 % 251) as u8).collect()
}

#[test]
fn a_picture_without_a_face_comes_out_unchanged() {
    let mut chain = Chain::default();
    load(&mut chain, &[c"eye-contact", c"auto-frame"]);
    let (mut src, mut dst) = (noise(), vec![7; PITCH * H * 3 / 2]);
    let (i, o) = (raw(&mut src, W), raw(&mut dst, PITCH));
    for _ in 0..3 {
        let (i, o) = (Frame::new(&i).unwrap(), Frame::new(&o).unwrap());
        chain.process(&i, &o, &[]).unwrap();
    }
    for (a, b) in src.chunks(W).zip(dst.chunks(PITCH)) {
        assert_eq!(a, &b[..W]);
        assert!(b[W..].iter().all(|p| *p == 7), "padding");
    }
}

#[test]
fn it_runs_in_place_and_answers_a_repeat_from_the_last_picture() {
    let mut chain = Chain::default();
    load(&mut chain, &[c"auto-frame"]);
    let first = noise();
    let mut buf = first.clone();
    let mut f = raw(&mut buf, W);
    chain
        .process(&Frame::new(&f).unwrap(), &Frame::new(&f).unwrap(), &[])
        .unwrap();
    assert_eq!(buf, first);
    buf.fill(0);
    f.flags = obc_module_sdk::abi::OBC_FRAME_FLAG_REPEAT;
    chain
        .process(&Frame::new(&f).unwrap(), &Frame::new(&f).unwrap(), &[])
        .unwrap();
    assert_eq!(buf, first);
}

#[test]
fn settings_change_while_running_and_survive_a_switch_of_stages() {
    let mut chain = Chain::default();
    load(&mut chain, &[c"eye-contact", c"auto-frame"]);
    let mut buf = noise();
    let f = raw(&mut buf, W);
    let live = [
        Param {
            stage: EYE_CONTACT,
            key: STRENGTH_KEY,
            value: Value::Int(35),
        },
        Param {
            stage: AUTO_FRAME,
            key: FRAMING_KEY,
            value: Value::Str("tight"),
        },
    ];
    chain
        .process(&Frame::new(&f).unwrap(), &Frame::new(&f).unwrap(), &live)
        .unwrap();
    assert_eq!(chain.strength, 0.35);
    assert_eq!(chain.framer.as_ref().unwrap().framing(), Framing::Tight);
    load(&mut chain, &[c"eye-contact"]);
    assert!(chain.framer.is_none());
    assert_eq!(chain.strength, 0.35);
}

#[test]
fn it_is_at_most_one_picture_behind() {
    let mut chain = Chain::default();
    load(&mut chain, &[c"eye-contact"]);
    for n in 1..=40u8 {
        let mut buf = vec![n; W * H * 3 / 2];
        let f = raw(&mut buf, W);
        chain
            .process(&Frame::new(&f).unwrap(), &Frame::new(&f).unwrap(), &[])
            .unwrap();
        assert!(buf[0] == n || buf[0] == n - 1, "{n}: {}", buf[0]);
        assert!(buf.iter().all(|p| *p == buf[0]));
    }
}

#[test]
fn a_new_source_does_not_get_the_face_of_the_old_one() {
    // Small and off centre, so that following it would move the crop.
    let face = || ec_vision::Face {
        points: (0..ec_vision::POINT_COUNT)
            .map(|i| {
                [
                    300.0 + (i % 20) as f32 * 10.0,
                    300.0 + (i / 20) as f32 * 10.0,
                    0.0,
                ]
            })
            .collect(),
        confidence: 1.0,
        head: Default::default(),
        eye_open: [1.0; 2],
        roi: ec_vision::Roi {
            cx: 400.0,
            cy: 420.0,
            side: 300.0,
            rotation: 0.0,
        },
        redetected: false,
    };
    for (flags, cropped) in [
        (0, true),
        (obc_module_sdk::abi::OBC_FRAME_FLAG_NEW_SOURCE, false),
    ] {
        let mut chain = Chain::default();
        load(&mut chain, &[c"auto-frame"]);
        chain.worker = Some(Worker::following(face()).unwrap());
        let mut buf = noise();
        let mut f = raw(&mut buf, W);
        // The crop starts to move on the second picture.
        for (pts_ns, flags) in [(0, flags), (100_000_000, 0)] {
            (f.pts_ns, f.flags) = (pts_ns, flags);
            chain
                .process(&Frame::new(&f).unwrap(), &Frame::new(&f).unwrap(), &[])
                .unwrap();
        }
        chain.collect(0).unwrap();
        assert_eq!(chain.last.as_ref().unwrap().crop.is_some(), cropped);
    }
}

#[test]
fn an_error_does_not_leave_older_pictures_behind() {
    let picture = || worker::Done {
        frame: ec_core::Frame::new(2, 2, ec_core::PixelFormat::Nv12, vec![0; 6], 0).unwrap(),
        time: 0.0,
        face: None,
    };
    let (results, done) = std::sync::mpsc::channel();
    for result in [Err("no face model".into()), Ok(picture()), Ok(picture())] {
        results.send(result).unwrap();
    }
    let mut worker = Worker::waiting(done, 3);
    worker.discard_pending().unwrap();
    // Nothing is in the works, and nothing old is left to be taken for new.
    assert!(worker.finished(0).unwrap().is_none());
}

#[test]
fn discarding_reports_a_thread_that_ended() {
    let (results, done) = std::sync::mpsc::channel();
    results.send(Err("no face model".into())).unwrap();
    drop(results);
    assert!(Worker::waiting(done, 2).discard_pending().is_err());
}

/// `FACE_NV12` names a 1920x1080 NV12 picture with one face in it.
#[test]
#[ignore = "needs a picture, and measures"]
fn a_face_is_framed_in_time() {
    let src = std::fs::read(std::env::var("FACE_NV12").unwrap()).unwrap();
    for stages in [
        &[c"eye-contact"][..],
        &[c"auto-frame"],
        &[c"eye-contact", c"auto-frame"],
    ] {
        let mut chain = Chain::default();
        load(&mut chain, stages);
        let (mut buf, mut dst) = (src.clone(), vec![0; W * H * 3 / 2]);
        let mut ms = Vec::new();
        for n in 0..240i64 {
            let next = Instant::now() + std::time::Duration::from_nanos(16_666_667);
            let mut i = raw(&mut buf, W);
            i.pts_ns = n * 16_666_667;
            let o = raw(&mut dst, W);
            let t = Instant::now();
            chain
                .process(&Frame::new(&i).unwrap(), &Frame::new(&o).unwrap(), &[])
                .unwrap();
            ms.push(t.elapsed().as_secs_f64() * 1e3);
            std::thread::sleep(next.saturating_duration_since(Instant::now()));
        }
        ms.sort_by(f64::total_cmp);
        let changed = src.iter().zip(&dst).filter(|(a, b)| a != b).count();
        assert!(changed > 0, "no face was found");
        println!(
            "{stages:?}: median {:.2} p95 {:.2} max {:.2} ms, zoom {:.2}, changed {changed}",
            ms[120],
            ms[228],
            ms[239],
            chain.framer.as_ref().map_or(1.0, |f| f.zoom()),
        );
        if let Ok(path) = std::env::var("FACE_OUT") {
            std::fs::write(format!("{path}-{}.nv12", stages.len()), &dst).unwrap();
        }
    }
}
