# Open Rain Radar Worker (Blood)

A tiny, zero-dependency [Blood](https://blood-lang.org) native binary that turns live 5-minute **EUMETNET OPERA** GeoTIFF radar composites (`CC BY 4.0`, no API key) into static Web Mercator paletted PNGs + `frames.json` for Open Rain.

## What it does

1. Lists recent `OPERA@YYYYMMDDTHHMM@0@DBZH.tiff` composites from `https://s3.r1.cloud.eumetsat.int/openradar-24h/` using `start-after` (~70 keys per poll, never hits S3's 1,000-key page limit).
2. Parses the tiled `512×512` float32 AdobeDeflate GeoTIFF in pure Blood (`std.compress.deflate`) — decompressing **only the tiles overlapping UK & Ireland** instead of the entire 3800×4400 European grid.
3. Reprojects from OPERA's ellipsoidal WGS84 LAEA grid into a Web Mercator (`EPSG:3857`) image (`896×1428`, ~1 km/px) via a precomputed lookup table.
4. Estimates storm motion on the recent observed frames using pure-Blood coarse-to-fine block matching and advects `+10m..+120m` forecast frames with RK2 semi-Lagrangian backward tracing.
5. Encodes 8-bit indexed PNGs (`~17–25 KB` each) using Open Rain's exact 6-color KNMI palette (`RadarPalette.light` / `dark` recolor them directly in place) and atomically writes `frames.json`.

## Footprint

- **Binary size:** ~800 KB standalone native executable (no Python, GDAL, NumPy, or OpenCV).
- **Live memory:** ~31 MiB RSS steady-state with the 160 km-padded advection grid (`1216×1748`), running inside a `96m` container limit (`docker-compose.radar.yml`).
- **Throughput:** ~8.6 s warm restart / ~3.4 s per 5-minute update (1 new GeoTIFF + 12 padded optical-flow forecast PNGs).
- **TLS:** Shells out to system `curl` (`std.sys.Process`) instead of Blood's unaudited pre-alpha TLS stack.

## Local development

```sh
cd radar-worker
blood check && blood test && blood lint
blood build -o ../build/radar-worker
../build/radar-worker --once --out /tmp/opera-test
```

## Docker build (Linux x86_64 for Omarchy)

```sh
docker build --platform linux/amd64 -t open-rain-radar:latest radar-worker/
```
