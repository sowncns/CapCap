import sys
import unittest
from pathlib import Path
from unittest.mock import patch

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "app"))
import native_accel as accel
import vocal_processor as vocal


class NativeTransforms(unittest.TestCase):
    def test_mdx_fft_and_overlap_add(self):
        model = vocal._STFT()
        rng = np.random.default_rng(43)
        data = rng.normal(0, 0.1, (1, 2, model.chunk_size)).astype(np.float32)
        spec = model.stft(data)
        self.assertEqual(spec.shape, (1, 4, 3072, 256))
        for ch in range(2):
            padded = np.pad(data[0, ch], 3072)
            for t in (0, 1, 128, 255):
                frame = padded[t*1024:t*1024+6144] * model.window_stft
                expected = np.fft.rfft(frame.astype(np.float64))[:-1]
                actual = spec[0, ch*2, :, t] + 1j * spec[0, ch*2+1, :, t]
                np.testing.assert_allclose(actual, expected, atol=1e-5)
        restored = model.istft(spec)
        # Restore the Nyquist component dropped by the MDX input layout.
        pad = np.zeros((1, 4, 1, 256), dtype=np.float32)
        for ch in range(2):
            frames = np.lib.stride_tricks.sliding_window_view(np.pad(data[0, ch], 3072), 6144)[::1024]
            pad[0, 2*ch, 0] = (frames * model.window_stft * (-1.)**np.arange(6144)).sum(axis=1)
        np.testing.assert_allclose(model.istft(spec, pad), data, atol=1e-6)
        with patch.object(vocal, "_rust_mod", None):
            np.testing.assert_allclose(restored, model.istft(spec), atol=1e-6)

    def test_fingerprint_matches_opencv(self):
        rng = np.random.default_rng(17)
        for shape in [(135, 960, 3), (48, 160, 3), (27, 39, 3)]:
            crop = rng.integers(0, 256, shape, dtype=np.uint8)
            mask = accel.compute_subtitle_fingerprint(crop)
            with patch.object(accel, "_rust_mod", None):
                np.testing.assert_array_equal(mask, accel.compute_subtitle_fingerprint(crop))

    def test_timeline_gain(self):
        for channels in (1, 2):
            src = np.linspace(-1, 1, 128, dtype=np.float32).reshape(-1, channels)
            dst = np.full_like(src, 0.4)
            expected = dst + src * 0.72
            accel.mix_gain(dst, src, 0.72)
            np.testing.assert_allclose(dst, expected, atol=1e-7)
