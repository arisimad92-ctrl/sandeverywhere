# Asset sources

The active sand material uses Poly Haven assets, licensed CC0:

- `textures/aerial_beach_01/aerial_beach_01_diff_4k.jpg` and `aerial_beach_01_nor_gl_4k.jpg`: [Aerial Beach 01](https://polyhaven.com/a/aerial_beach_01), 4K albedo and OpenGL normal maps. The scan is coastal, not a Sahara photogrammetry capture; it is used only for wind-rippled sand microdetail. Its source dimensions are 30 m x 30 m, matched by the terrain UV scale.
- The dune silhouette, lee slopes, warm color response, and lighting are generated in the Godot scene. Roughness is a fixed matte value in the shader.
- In-game attribution is shown in the HUD: "Sand textures: Poly Haven / CC0".
