# Landscapes

Real ground and horizon around the sky map. Both are places in South Africa, **not your own surroundings**.

| File | Original | Credit |
|---|---|---|
| hilltop.astc, hilltop.json | `syferfontein_0d_clear.jpg`, https://polyhaven.com/a/syferfontein_0d_clear | Greg Zaal, Poly Haven |
| desert.astc, desert.json | `goegap.jpg`, https://polyhaven.com/a/goegap | Greg Zaal, Poly Haven |

Licence: CC0 (no rights reserved), https://polyhaven.com/license. Credit is not required; COSMOS gives it anyway.

Changes, made by `Scripts/prepare-sky-scenery.swift`:

- The sky is cut away along the skyline. COSMOS calculates its own sky, and lights the ground with it.
- Reduced and compressed (ASTC, with smaller copies). The JSON file holds the height of the skyline, which hides what is behind the hills.
- Hilltop only: photographed at dusk, so its colours were balanced to neutral light and the glow of the sunset was taken out of the distance.
  The skyline was partly read by eye (`Scripts/hilltop-skyline.json`), and the picture was raised by 0.3 degrees.

| Original | Bytes | SHA-256 |
|---|---|---|
| syferfontein_0d_clear.jpg | 5,306,992 | 5f101046ec0dc38019c59f173beb572724a399621b2e36ae08714f8f73093ec9 |
| goegap.jpg | 6,050,862 | 62919c5b11e78a52e0ce320b0d425bc44f9beb153bc6b0e561cc4115df60ddd1 |
