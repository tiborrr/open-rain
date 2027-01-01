#!/usr/bin/env python3
"""Makes the clouds and the moon in assets/images/sky/.

    python3 -m venv v && v/bin/pip install numpy scipy pillow
    v/bin/python tool/sky_images.py

The clouds are heaps of noise in 3D that light falls through from above. The
moon is the near side of NASA's map (public domain, NASA's Scientific
Visualization Studio, https://svs.gsfc.nasa.gov/4720).
"""

import io
import pathlib
import urllib.request

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter, map_coordinates, zoom
from scipy.spatial import cKDTree

OUT = pathlib.Path(__file__).resolve().parent.parent / 'assets/images/sky'
MOON_MAP = 'https://svs.gsfc.nasa.gov/vis/a000000/a004700/a004720/lroc_color_2k.jpg'


def vnoise(shape, cell, rng, wrapx=False):
    n = [int(np.ceil(s / cell)) + 3 for s in shape]
    if wrapx:
        n[2] = max(1, round(shape[2] / cell))
    g = rng.random(n).astype(np.float32)
    idx = [np.arange(s) / cell + 1 for s in shape]
    if wrapx:
        idx[2] = np.arange(shape[2]) * n[2] / shape[2]

    def ax(a, i, axis, wrap):
        f = np.floor(i).astype(int)
        t = (i - f).astype(np.float32)
        t = t * t * (3 - 2 * t)
        m = a.shape[axis]
        A = np.take(a, f % m if wrap else np.clip(f, 0, m - 1), axis)
        B = np.take(a, (f + 1) % m if wrap else np.clip(f + 1, 0, m - 1), axis)
        s = [1, 1, 1]
        s[axis] = -1
        t = t.reshape(s)
        return A * (1 - t) + B * t

    g = ax(g, idx[0], 0, False)
    g = ax(g, idx[1], 1, False)
    return ax(g, idx[2], 2, wrapx)


def fbm(shape, cell, rng, octs, gain=0.5, wrapx=False, yz=1):
    o = 0
    a = 1
    t = 0
    for i in range(octs):
        o = o + a * vnoise(shape, cell, rng, wrapx)
        t += a
        a *= gain
        cell /= 2.03
    return o / t


def worley(shape, cell, rng):
    # inverted distance to jittered points: round billows
    n = [int(np.ceil(s / cell)) + 2 for s in shape]
    p = np.stack(np.meshgrid(*[np.arange(k) for k in n], indexing='ij'), -1).reshape(
        -1, 3
    ) + rng.random((n[0] * n[1] * n[2], 3))
    p = (p - 1) * cell
    q = 2 if cell > 14 else 1
    ax = [np.arange(0, s + q, q) for s in shape]
    pts = (
        np.stack(np.meshgrid(*ax, indexing='ij'), -1).reshape(-1, 3).astype(np.float32)
    )
    d = (
        cKDTree(p)
        .query(pts, workers=-1)[0]
        .reshape([len(a) for a in ax])
        .astype(np.float32)
        / cell
    )
    if q == 2:
        d = zoom(d, [2, 2, 2], order=1)
    return 1 - d[: shape[0], : shape[1], : shape[2]]


def light(d, ext, sun=(0.35, 0.25)):
    # shadow from above, leaning: light comes from the upper left and the front
    D, H, W = d.shape
    T = np.zeros_like(d)
    acc = np.zeros((D, W), np.float32)
    for y in range(H):
        a = np.roll(acc, 0)
        zz, xx = np.mgrid[0:D, 0:W].astype(np.float32)
        a = map_coordinates(acc, [zz - sun[1], xx - sun[0]], order=1, mode='constant')
        T[:, y] = a
        acc = a + d[:, y]
        if y % 6 == 0:
            acc = gaussian_filter(acc, 0.8)
    return np.exp(-ext * T) * 0.62 + np.exp(-ext * 0.22 * T) * 0.38


def render(d, ext_view, ext_sun, amb):
    D, H, W = d.shape
    L = light(d, ext_sun)
    up = np.linspace(1, 0, H)[None, :, None]
    S = L * (1 - amb) + amb * (0.55 + 0.45 * up)
    powder = 1 - 0.35 * np.exp(-d * 6)
    S = S * powder / (1)
    C = np.zeros((H, W), np.float32)
    Tr = np.ones((H, W), np.float32)
    for z in range(D):
        a = 1 - np.exp(-ext_view * d[z])
        C += Tr * a * S[z]
        Tr *= 1 - a
    A = 1 - Tr
    return C / np.maximum(A, 1e-3), A


def save(C, A, name, size, lo=None, hi=None, border=0):
    m = A > 0.5
    if lo is None:
        lo, hi = np.percentile(C[m], [1, 99.3])
    v = np.clip((C - lo) / (hi - lo), 0, 1)
    im = np.dstack([v, v, v, A])
    im[..., :3] = np.where(A[..., None] > 0.004, im[..., :3], 0.6)
    # The other side goes on in the border, so no line shows between two of them.
    im = np.pad(im, ((0, 0), (border, border), (0, 0)), mode='wrap')
    size = (size[0] + 2 * border, size[1])
    Image.fromarray((np.clip(im, 0, 1) * 255).astype('uint8')).resize(
        size, Image.LANCZOS
    ).save(OUT / f'{name}.webp', quality=82, method=6)


def cum(seed, name, puffs):
    rng = np.random.default_rng(seed)
    D, H, W = 170, 230, 500
    z, y, x = np.mgrid[0:D, 0:H, 0:W].astype(np.float32)
    base = H * 0.82
    sdf = np.full((D, H, W), 1e3, np.float32)
    for u, h, r in puffs:
        cx = W * u
        cy = base - h
        cz = D / 2 + rng.uniform(-1, 1) * 22
        s = np.sqrt(((x - cx) * 0.86) ** 2 + ((y - cy) * 1.1) ** 2 + (z - cz) ** 2) - r
        k = 20
        t = np.clip(0.5 + 0.5 * (sdf - s) / k, 0, 1)
        sdf = sdf * (1 - t) + s * t - k * t * (1 - t)
    b = (
        0.5 * worley((D, H, W), 42, rng)
        + 0.31 * worley((D, H, W), 19, rng)
        + 0.19 * worley((D, H, W), 9, rng)
    )
    f = fbm((D, H, W), 34, rng, 5, 0.56)
    s = sdf - (b - 0.42) * 56 - (f - 0.5) * 52
    s = s + np.clip((y - base + (f - 0.5) * 30) / 9, 0, None) * 6
    d = np.clip(-s / 14, 0, 1)
    d *= 0.35 + 1.1 * f
    C, A = render(d, 0.11, 0.035, 0.34)
    ys, xs = np.where(A > 0.02)
    C = C[ys.min() : ys.max() + 1, xs.min() : xs.max() + 1]
    A = A[ys.min() : ys.max() + 1, xs.min() : xs.max() + 1]
    save(C, A, name, (C.shape[1], C.shape[0]))


def deck(seed, name, rows, W=900, H=230, stretch=1.15, thin=0):
    # Each row: where its clouds end, how many, how large and how light. A deck
    # with few of them has gaps, to see the one behind it.
    rng = np.random.default_rng(seed)
    C = np.zeros((H, W))
    A = np.zeros((H, W))
    for yb, n, scale, shade in rows:
        for k in rng.permutation(n):
            im = src[rng.integers(3)]
            s = scale * rng.uniform(0.8, 1.25)
            im = im.resize(
                (int(im.width * s * stretch), int(im.height * s)), Image.LANCZOS
            )
            if rng.random() < 0.5:
                im = im.transpose(Image.FLIP_LEFT_RIGHT)
            a = np.asarray(im).astype(float) / 255
            h, w = a.shape[:2]
            x0 = int((k + rng.uniform(-0.3, 0.3)) * W / n)
            y0 = int(yb * H - h + rng.uniform(-12, 12))
            ys = np.arange(h) + y0
            ok = (ys >= 0) & (ys < H)
            if not ok.any():
                continue
            xs = (np.arange(w) + x0) % W
            ii = np.ix_(ys[ok], xs)
            al = a[ok][..., 3]
            v = np.clip(
                a[ok][..., 0] * shade * np.linspace(1.05, 0.72, h)[ok][:, None], 0, 1
            )
            C[ii] = C[ii] * (1 - al) + v * al
            A[ii] = A[ii] * (1 - al) + al
    pre = C
    A = np.clip(A, 0, 1)
    v = pre / np.maximum(A, 1e-3)
    if thin:
        # The wind tears holes in it.
        n = fbm((1, H * 2, W // 2), 34, rng, 5, 0.6, wrapx=True)[0]
        n = zoom(n, (0.5, 2), order=1)[:H]
        A = gaussian_filter(A, 2, mode=('nearest', 'wrap'))
        A *= np.clip((n - thin) / 0.28, 0, 1)
    fade = np.clip((1 - np.linspace(0, 1, H)) / 0.25, 0, 1)[:, None]
    save(v, A * fade, name, (W, H), 0.12, 1.02, border=4)


def fog():
    rng = np.random.default_rng(3)
    W, H = 900, 200
    n = fbm((1, H * 2, W // 3), 46, rng, 4, 0.5, wrapx=True)[0]
    n = zoom(n, (0.5, 3), order=1)[:H]
    n = gaussian_filter(n, (5, 10), mode=('nearest', 'wrap'))
    y = np.linspace(-1, 1, H)[:, None]
    A = np.clip((n - n.min()) / (n.max() - n.min()) * 1.5 - 0.35, 0, 1) * np.clip(
        1 - y * y, 0, 1
    )
    save(np.clip(0.35 + n, 0, 1), A, 'fog', (W, H), 0.5, 1.1, border=4)


def moon():
    im = (
        np.asarray(
            Image.open(io.BytesIO(urllib.request.urlopen(MOON_MAP).read())).convert(
                'RGB'
            )
        ).astype(np.float32)
        / 255
    )
    H, W, _ = im.shape
    N = 1024
    y, x = np.mgrid[0:N, 0:N]
    X = (x + 0.5) / N * 2 - 1
    Y = 1 - (y + 0.5) / N * 2
    r2 = X * X + Y * Y
    Z = np.sqrt(np.clip(1 - r2, 0, 1))
    lat = np.arcsin(np.clip(Y, -1, 1))
    lon = np.arctan2(X, Z)
    u = (lon / (2 * np.pi) + 0.5) * W - 0.5
    v = (0.5 - lat / np.pi) * H - 0.5
    o = np.stack(
        [
            map_coordinates(im[..., c], [v, u], order=1, mode='grid-wrap')
            for c in range(3)
        ],
        -1,
    )
    g = o.mean(-1, keepdims=True)
    o = g + (o - g) * 0.6
    m = r2 < 0.97
    lo, hi = np.percentile(o[m], [1, 99.5])
    o = np.clip((o - lo) / (hi - lo), 0, 1) ** 0.8 * 0.72 + 0.28
    o *= np.array([1, 0.985, 0.945])
    o *= 0.72 + 0.28 * Z[..., None] ** 0.5
    a = np.clip((1 - np.sqrt(r2)) * N / 2, 0, 1)
    rgba = np.dstack([o, a])
    Image.fromarray((np.clip(rgba, 0, 1) * 255).astype('uint8')).resize(
        (288, 288), Image.LANCZOS
    ).save(OUT / 'moon.webp', quality=82, method=6)


if __name__ == '__main__':
    cum(
        11,
        'cumulus1',
        [
            (0.24, 26, 30),
            (0.36, 44, 46),
            (0.5, 60, 56),
            (0.63, 42, 46),
            (0.75, 28, 34),
            (0.44, 28, 42),
            (0.57, 26, 42),
        ],
    )
    cum(
        29,
        'cumulus2',
        [(0.3, 24, 28), (0.42, 34, 38), (0.55, 40, 42), (0.67, 30, 34), (0.76, 20, 24)],
    )
    cum(
        7,
        'cumulus3',
        [
            (0.2, 24, 28),
            (0.33, 38, 42),
            (0.44, 72, 48),
            (0.5, 38, 50),
            (0.62, 52, 46),
            (0.74, 32, 38),
            (0.84, 20, 24),
        ],
    )
    src = [Image.open(OUT / f'cumulus{i}.webp') for i in (1, 2, 3)]
    # From the back to the front. Each moves at its own speed.
    deck(2, 'deck1', [(0.22, 6, 1.0, 0.62), (0.4, 6, 0.95, 0.72), (0.54, 6, 0.9, 0.8)])
    deck(8, 'deck2', [(0.6, 3, 0.9, 0.92)])
    deck(5, 'deck3', [(0.72, 3, 0.8, 1.0)])
    deck(4, 'scud', [(0.8, 4, 0.55, 0.85)], stretch=1.9, thin=0.34)
    fog()
    moon()
