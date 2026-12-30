//! Finds the face and turns the eyes on a thread of its own.
//!
//! Both take longer than one frame at 60 fps leaves beside the background blur,
//! so the caller goes on with the picture before while this one is worked on.

use std::sync::mpsc::{Receiver, Sender, channel};
use std::thread::JoinHandle;

use ec_core::Frame;
use ec_vision::{EyeCorrector, Face, FaceTracker};

use crate::framing::Rect;

/// The framing eases over most of a second, so it does not need every frame's face.
const FRAMING_INTERVAL: u32 = 3;
/// The face is followed on one frame and the eye model runs on the next.
const EYE_INTERVAL: u32 = 2;
/// The detector looks at the whole picture; with nobody there, look less often.
const SEARCH_INTERVAL: u32 = 6;

pub struct Job {
    pub frame: Frame,
    /// Seconds.
    pub time: f64,
    /// Of the eye contact, 0 to 1.
    pub strength: f32,
}

pub struct Done {
    pub frame: Frame,
    pub time: f64,
    pub face: Option<Rect>,
}

enum Order {
    Work(Job),
    Reset,
}

pub struct Worker {
    orders: Option<Sender<Order>>,
    done: Receiver<Result<Done, String>>,
    thread: Option<JoinHandle<()>>,
    in_flight: usize,
}

struct Models {
    tracker: FaceTracker,
    eyes: Option<EyeCorrector>,
    face: Option<Face>,
    /// Frames to go before the face is looked for again.
    wait: u32,
}

impl Models {
    fn new(eye_contact: bool) -> Result<Models, String> {
        Ok(Models {
            tracker: FaceTracker::new(1).map_err(|e| e.to_string())?,
            eyes: match eye_contact {
                true => Some(EyeCorrector::new(1).map_err(|e| e.to_string())?),
                false => None,
            },
            face: None,
            wait: 0,
        })
    }

    fn reset(&mut self) {
        self.tracker.reset();
        if let Some(eyes) = &mut self.eyes {
            eyes.reset();
        }
        self.face = None;
        self.wait = 0;
    }

    fn run(&mut self, job: Job) -> Result<Done, String> {
        let Job {
            mut frame,
            time,
            strength,
        } = job;
        let tracked = self.wait == 0;
        if tracked {
            self.face = self
                .tracker
                .track(&frame, time)
                .map_err(|e| e.to_string())?;
            self.wait = match (&self.face, &self.eyes) {
                (None, _) => SEARCH_INTERVAL,
                (Some(_), Some(_)) => EYE_INTERVAL,
                (Some(_), None) => FRAMING_INTERVAL,
            };
        }
        self.wait -= 1;
        if let Some(eyes) = &mut self.eyes {
            eyes.settings.strength = strength;
            match &self.face {
                Some(face) => {
                    eyes.correct(&mut frame, face, time, tracked)
                        .map_err(|e| e.to_string())?;
                }
                None => eyes.pause(),
            }
        }
        Ok(Done {
            frame,
            time,
            face: self.face.as_ref().map(face_box),
        })
    }
}

impl Worker {
    pub fn new(eye_contact: bool) -> Result<Worker, String> {
        Worker::spawn(Models::new(eye_contact)?)
    }

    /// A worker that found `face` on the frame before.
    #[cfg(test)]
    pub fn following(face: Face) -> Result<Worker, String> {
        let mut models = Models::new(false)?;
        (models.face, models.wait) = (Some(face), FRAMING_INTERVAL - 1);
        Worker::spawn(models)
    }

    /// A worker without a thread, that waits for `in_flight` results from `done`.
    #[cfg(test)]
    pub fn waiting(done: Receiver<Result<Done, String>>, in_flight: usize) -> Worker {
        Worker {
            orders: None,
            done,
            thread: None,
            in_flight,
        }
    }

    fn spawn(mut models: Models) -> Result<Worker, String> {
        let (orders, todo) = channel();
        let (finished, done) = channel();
        let thread = std::thread::Builder::new()
            .name("face-effects".into())
            .spawn(move || {
                for order in todo {
                    match order {
                        Order::Work(job) => {
                            if finished.send(models.run(job)).is_err() {
                                break;
                            }
                        }
                        Order::Reset => models.reset(),
                    }
                }
            })
            .map_err(|e| e.to_string())?;
        Ok(Worker {
            orders: Some(orders),
            done,
            thread: Some(thread),
            in_flight: 0,
        })
    }

    pub fn start(&mut self, job: Job) -> Result<(), String> {
        self.send(Order::Work(job))?;
        self.in_flight += 1;
        Ok(())
    }

    /// Forgets the face: the jobs started from here on are of another source.
    pub fn reset(&mut self) -> Result<(), String> {
        self.send(Order::Reset)
    }

    fn send(&self, order: Order) -> Result<(), String> {
        let orders = self.orders.as_ref().ok_or("the face thread is gone")?;
        orders
            .send(order)
            .map_err(|_| "the face thread ended".into())
    }

    /// Waits for the jobs in the works and drops them, with their errors: they are of an old source.
    pub fn discard_pending(&mut self) -> Result<(), String> {
        while self.in_flight > 0 {
            let _ = self.done.recv().map_err(|_| "the face thread ended")?;
            self.in_flight -= 1;
        }
        Ok(())
    }

    /// The oldest finished picture. Waits for one while more than `behind` are in the works.
    pub fn finished(&mut self, behind: usize) -> Result<Option<Done>, String> {
        let result = if self.in_flight > behind {
            self.done.recv().map_err(|_| "the face thread ended")?
        } else {
            match self.done.try_recv() {
                Ok(r) => r,
                Err(_) => return Ok(None),
            }
        };
        self.in_flight -= 1;
        result.map(Some)
    }
}

impl Drop for Worker {
    fn drop(&mut self) {
        self.orders = None;
        if let Some(t) = self.thread.take() {
            let _ = t.join();
        }
    }
}

/// The box around the points of a face.
fn face_box(face: &Face) -> Rect {
    let range = |axis: usize| {
        face.points
            .iter()
            .fold((f32::INFINITY, f32::NEG_INFINITY), |(lo, hi), p| {
                (lo.min(p[axis]), hi.max(p[axis]))
            })
    };
    let ((x0, x1), (y0, y1)) = (range(0), range(1));
    Rect {
        x: x0.into(),
        y: y0.into(),
        width: (x1 - x0).into(),
        height: (y1 - y0).into(),
    }
}
