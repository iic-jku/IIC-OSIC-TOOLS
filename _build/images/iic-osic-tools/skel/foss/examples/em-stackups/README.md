<!--
SPDX-FileCopyrightText: 2026 IIC-OSIC-TOOLS contributors
SPDX-License-Identifier: Apache-2.0
-->
# Routing stackups for sky130A and gf180mcuD

These nominal routing stackups have not been validated against silicon. [LAYERS.md](LAYERS.md) gives the sources, assumptions and conflicting process values.

Load a stackup by path in the image. Either command accepts `sky130A.xml` or `gf180mcuD.xml` in the corresponding tool directory.

```sh
python3 -c 'from gds2openEMS import stackup_reader; _, _, metals = stackup_reader.read_substrate("/foss/examples/em-stackups/openems/sky130A.xml"); print(metals.getlayernumbers())'
python3 -c 'from gds2palace import stackup_reader; _, _, metals = stackup_reader.read_substrate("/foss/examples/em-stackups/palace/gf180mcuD.xml"); print(metals.getlayernumbers())'
```

For native GDS, pass `metals_list=metals` and `purposelist=[0]` to `gds_reader.read_gds`. In gds2openEMS 0.12.0 and gds2palace 0.18.0 the sky130A format 3.2 files override that default with datatype 20 for LI through Metal5 and 44 for the cuts. The gf180mcuD format 3.1 files use datatype 0 for all five metals and four vias, with Metal5 on 81/0 (11 kÅ option).

## Limits

- Replace the assumed 200 µm substrate thickness and 10 Ω·cm resistivity with values for your die. The model uses planar dielectrics with zero loss tangent and uniform via plugs including contact resistance. It omits devices, MIM structures, redistribution layers and passivation openings.
- The sky130A Mcon resistance is 9.3 Ω per cut in the extraction data versus 152 Ω in the public table. For gf180mcuD the Metal2 to Metal1 capacitance is about 59 aF/µm² versus 39.4 typical in the generic table.
- In a comparison of an 8 µm by 300 µm Metal5 line over Metal1 at 90 and 100 GHz, effective permittivity differed from a two-dimensional electrostatic estimate by up to 18.7% for sky130A and 16.4% for gf180mcuD with second-order Palace. Both exceed 15%. The openEMS results were within 6%. The two solvers differed by up to 3.17% in the real part of the impedance and 12.22% in effective permittivity. The results depend on the mesh.
