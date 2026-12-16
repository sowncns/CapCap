use numpy::{PyReadonlyArray1, PyReadwriteArray1};
use pyo3::exceptions::PyValueError;
use pyo3::prelude::*;

pub fn register(m: &Bound<'_, PyModule>) -> PyResult<()> {
    m.add_function(wrap_pyfunction!(stretch_into, m)?)?;
    m.add_function(wrap_pyfunction!(mix_loop, m)?)?;
    m.add_function(wrap_pyfunction!(duck_mono_16k, m)?)?;
    Ok(())
}

/// Match np.linspace + np.interp on interleaved PCM, including both endpoints.
#[pyfunction]
fn stretch_into(
    mut dst: PyReadwriteArray1<'_, f32>,
    src: PyReadonlyArray1<'_, f32>,
    channels: usize,
) -> PyResult<()> {
    let out = dst.as_slice_mut()?;
    let samples = src.as_slice()?;
    if !(1..=2).contains(&channels)
        || samples.is_empty()
        || samples.len() % channels != 0
        || out.len() % channels != 0
    {
        return Err(PyValueError::new_err("Invalid PCM dimensions"));
    }
    let count = out.len() / channels;
    let frames = samples.len() / channels;
    if count == frames {
        out.copy_from_slice(samples);
        return Ok(());
    }
    let step = (frames - 1) as f64 / count.saturating_sub(1).max(1) as f64;
    for (i, frame) in out.chunks_exact_mut(channels).enumerate() {
        let position = if i > 0 && i + 1 == count {
            (frames - 1) as f64
        } else {
            i as f64 * step
        };
        let left = position as usize;
        let right = (left + 1).min(frames - 1);
        let frac = position - left as f64;
        for (c, y) in frame.iter_mut().enumerate() {
            let a = samples[left * channels + c] as f64;
            let b = samples[right * channels + c] as f64;
            *y = (a + frac * (b - a)) as f32;
        }
    }
    Ok(())
}

#[pyfunction]
fn mix_loop(
    mut dst: PyReadwriteArray1<'_, f32>,
    src: PyReadonlyArray1<'_, f32>,
    gain: f32,
) -> PyResult<()> {
    let samples = src.as_slice()?;
    if samples.is_empty() {
        return Err(PyValueError::new_err("Missing loop samples"));
    }
    for part in dst.as_slice_mut()?.chunks_mut(samples.len()) {
        for (out, sample) in part.iter_mut().zip(samples) {
            *out += sample * gain;
        }
    }
    Ok(())
}

fn scale(sample: i16, gain: f64) -> i16 {
    // audioop.mul floors negative PCM values and saturates after every pass.
    (sample as f64 * gain).floor() as i16
}

fn fade(i: usize, duration: usize, from: f64, to: f64) -> f64 {
    // PyDub uses one step per millisecond for fades longer than 100 ms.
    let unit = if duration > 1600 { 16 } else { 1 };
    from + ((to - from) / (duration / unit) as f64) * (i / unit) as f64
}

#[pyfunction]
fn duck_mono_16k(
    mut pcm: PyReadwriteArray1<'_, i16>,
    ranges: Vec<(usize, usize)>,
    gain: f64,
    attack_ms: usize,
    release_ms: usize,
) -> PyResult<()> {
    let samples = pcm.as_slice_mut()?;
    if !gain.is_finite() || ranges.iter().any(|&(a, b)| a > b || b > samples.len() / 16) {
        return Err(PyValueError::new_err("Invalid ducking parameters"));
    }
    for (start, end) in ranges {
        let clip = &mut samples[start * 16..end * 16];
        let attack = attack_ms.min(end - start) * 16;
        let release = release_ms.min(end - start) * 16;
        let tail = clip.len() - release;
        for (i, sample) in clip.iter_mut().enumerate() {
            let mut y = scale(*sample, gain);
            if attack > 0 {
                y = scale(
                    y,
                    if i < attack {
                        fade(i, attack, 1.0, gain)
                    } else {
                        gain
                    },
                );
            }
            if release > 0 {
                y = scale(
                    y,
                    if i < tail {
                        gain
                    } else {
                        fade(i - tail, release, gain, 1.0)
                    },
                );
            }
            *sample = y;
        }
    }
    Ok(())
}
