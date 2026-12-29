//! Scales a crop of an NV12 picture back to the whole picture, on the CPU.

use crate::framing::Rect;

/// For each output sample: the first source sample and the weight of the next one (of 256).
fn steps(start: f64, length: f64, out: usize) -> Vec<(usize, u16)> {
    let scale = length / out as f64;
    (0..out)
        .map(|i| {
            let at = (start + (i as f64 + 0.5) * scale - 0.5).clamp(0.0, (out - 1) as f64);
            let first = (at as usize).min(out - 2);
            (first, ((at - first as f64) * 256.0).round() as u16)
        })
        .collect()
}

/// One plane whose samples are `N` interleaved bytes.
fn plane<const N: usize>(
    src: &[u8],
    (width, height): (usize, usize),
    crop: &Rect,
    dst: &mut [u8],
    pitch: usize,
) {
    let columns = steps(crop.x, crop.width, width);
    let rows = steps(crop.y, crop.height, height);
    // The two source rows of the last output row, already scaled across.
    let mut lines = [vec![0u16; width * N], vec![0u16; width * N]];
    let mut held = [usize::MAX; 2];
    for (y, &(first, weight)) in rows.iter().enumerate() {
        if held[1] == first {
            lines.swap(0, 1);
            held.swap(0, 1);
        }
        for k in 0..2 {
            if held[k] == first + k {
                continue;
            }
            held[k] = first + k;
            let row = &src[(first + k) * width * N..][..width * N];
            for (out, &(x, w)) in lines[k].chunks_exact_mut(N).zip(&columns) {
                let pair = &row[x * N..x * N + 2 * N];
                for c in 0..N {
                    out[c] = u16::from(pair[c]) * (256 - w) + u16::from(pair[c + N]) * w;
                }
            }
        }
        let w = u32::from(weight);
        let out = &mut dst[y * pitch..][..width * N];
        for ((o, &a), &b) in out.iter_mut().zip(&lines[0]).zip(&lines[1]) {
            *o = ((u32::from(a) * (256 - w) + u32::from(b) * w + (1 << 15)) >> 16) as u8;
        }
    }
}

/// Scales `crop` of `src` (NV12 without padding) to the whole of `y` and `uv`.
pub fn nv12(
    src: &[u8],
    (width, height): (usize, usize),
    crop: &Rect,
    (y, y_pitch): (&mut [u8], usize),
    (uv, uv_pitch): (&mut [u8], usize),
) {
    let (luma, chroma) = src.split_at(width * height);
    let half = Rect {
        x: crop.x / 2.0,
        y: crop.y / 2.0,
        width: crop.width / 2.0,
        height: crop.height / 2.0,
    };
    std::thread::scope(|s| {
        s.spawn(|| plane::<2>(chroma, (width / 2, height / 2), &half, uv, uv_pitch));
        plane::<1>(luma, (width, height), crop, y, y_pitch);
    });
}

#[cfg(test)]
mod tests {
    use super::*;
    const W: usize = 1920;
    const H: usize = 1080;

    fn rect(x: f64, y: f64, width: f64, height: f64) -> Rect {
        Rect {
            x,
            y,
            width,
            height,
        }
    }

    fn run(src: &[u8], crop: Rect, pitch: usize) -> (Vec<u8>, Vec<u8>) {
        let (mut y, mut uv) = (vec![7; pitch * H], vec![7; pitch * H / 2]);
        nv12(src, (W, H), &crop, (&mut y, pitch), (&mut uv, pitch));
        (y, uv)
    }

    #[test]
    fn the_whole_picture_comes_back_unchanged_and_padding_is_left_alone() {
        let src: Vec<u8> = (0..W * H * 3 / 2).map(|i| (i * 31 % 251) as u8).collect();
        let (y, uv) = run(&src, rect(0.0, 0.0, W as f64, H as f64), W + 64);
        for (rows, out) in [(&src[..W * H], &y), (&src[W * H..], &uv)] {
            for (a, b) in rows.chunks(W).zip(out.chunks(W + 64)) {
                assert_eq!(a, &b[..W]);
                assert!(b[W..].iter().all(|p| *p == 7));
            }
        }
    }

    #[test]
    fn a_flat_picture_stays_flat_up_to_white() {
        for level in [0u8, 1, 128, 255] {
            let (y, uv) = run(
                &vec![level; W * H * 3 / 2],
                rect(311.3, 97.7, 1280.0, 720.0),
                W,
            );
            assert!(y.iter().chain(&uv).all(|p| *p == level), "{level}");
        }
    }

    #[test]
    fn the_crop_lands_on_the_whole_picture() {
        // A slope across: the output's edges must show the crop's edges.
        let mut src = vec![128u8; W * H * 3 / 2];
        for (i, p) in src[..W * H].iter_mut().enumerate() {
            *p = (i % W / 8) as u8;
        }
        let (y, _) = run(&src, rect(320.0, 180.0, 1280.0, 720.0), W);
        assert_eq!((y[0], y[W - 1]), (40, 199));
    }

    #[test]
    #[ignore = "a measurement"]
    fn speed() {
        let src = vec![90u8; W * H * 3 / 2];
        let (mut y, mut uv) = (vec![0; W * H], vec![0; W * H / 2]);
        let crop = rect(311.3, 97.7, 1280.0, 720.0);
        let mut ms: Vec<f64> = (0..300)
            .map(|_| {
                let t = std::time::Instant::now();
                nv12(&src, (W, H), &crop, (&mut y, W), (&mut uv, W));
                t.elapsed().as_secs_f64() * 1e3
            })
            .collect();
        ms.sort_by(f64::total_cmp);
        println!("median {:.2} ms, p95 {:.2} ms", ms[150], ms[285]);
    }
}
