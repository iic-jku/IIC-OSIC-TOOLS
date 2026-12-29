<!--
SPDX-FileCopyrightText: 2026 IIC-OSIC-TOOLS contributors
SPDX-License-Identifier: Apache-2.0
-->
# Nominal routing stack sources

The paths refer to IIC-OSIC-TOOLS 2026.11. Both PDKs identify open_pdks revision 1689ac3f2dc763876eaf967227c7dfe831b031ae in `/foss/pdks/PDK/SOURCES`. Substitute the case-sensitive PDK name in these paths.

| Key | File |
|---|---|
| M | `/foss/pdks/PDK/libs.tech/magic/PDK.tech` |
| P | `/usr/local/lib/python3.12/dist-packages/klayout_pex_protobuf/tech/PDK/process_stack/nominal.pb.json` |
| R | Same parent as process_stack, then `resistance/nominal.pb.json` |
| S | `/foss/pdks/sky130A/libs.ref/sky130_fd_sc_hd/techlef/sky130_fd_sc_hd__nom.tlef` |
| G | `/foss/pdks/gf180mcuD/libs.ref/gf180mcu_fd_sc_mcu7t5v0/techlef/gf180mcu_fd_sc_mcu7t5v0__nom.tlef` |

Dimensions in µm from the top of silicon. Metal z and thickness t come from the two P lines. A via starts at the preceding conductor top, its P lines give t and cut width w. Every top equals z+t. The tables give Magic line numbers for native layer/datatype and resistance. Divide Magic milliohms by 1000 (M 5091 SKY, 3312 GF). Metal R is Ω/square and σ = 10⁶/(R t). For a via, R is Ω per minimum cut. Assume a uniform square plug with σ = 10⁶ t/(R w²), including interfaces. Integer S/m rounded to nearest. Keep individual cuts for arrays. No merging, current crowding correction or independent contact model.

## sky130A

| XML | Native GDS | z | t | top | R | w | σ S/m | M GDS | P geometry | M R |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|
| LI | 67/20 | 0.9361 | 0.1 | 1.0361 | 12.8 | n/a | 781250 | 4027 | 148–149 | 5117 |
| Mcon | 67/44 | 1.0361 | 0.34 | 1.3761 | 9.3 | 0.17 | 1265022 | 4028 | 145–146 | 5132 |
| Metal1 | 68/20 | 1.3761 | 0.36 | 1.7361 | 0.125 | n/a | 22222222 | 4030 | 184–185 | 5118 |
| Via1 | 68/44 | 1.7361 | 0.27 | 2.0061 | 4.5 | 0.15 | 2666667 | 4031 | 181–182 | 5133 |
| Metal2 | 69/20 | 2.0061 | 0.36 | 2.3661 | 0.125 | n/a | 22222222 | 4032 | 218–219 | 5119 |
| Via2 | 69/44 | 2.3661 | 0.42 | 2.7861 | 3.41 | 0.2 | 3079179 | 4033 | 215–216 | 5134 |
| Metal3 | 70/20 | 2.7861 | 0.845 | 3.6311 | 0.047 | n/a | 25179403 | 4034 | 252–253 | 5120 |
| Via3 | 70/44 | 3.6311 | 0.39 | 4.0211 | 3.41 | 0.2 | 2859238 | 4035 | 249–250 | 5137 |
| Metal4 | 71/20 | 4.0211 | 0.845 | 4.8661 | 0.047 | n/a | 25179403 | 4036 | 319–320 | 5121 |
| Via4 | 71/44 | 4.8661 | 0.505 | 5.3711 | 0.38 | 0.8 | 2076480 | 4037 | 316–317 | 5138 |
| Metal5 | 72/20 | 5.3711 | 1.26 | 6.6311 | 0.029 | n/a | 27367269 | 4038 | 377–378 | 5122 |

R 81–102 and 119–135 support the resistances. The public SKY extraction table 91 lists 152000 mΩ for MCON, equivalent to 152 Ω per cut if interpreted as a contact value. The installed nominal S 93, M 5132 and R give 9.3 Ω. The plug follows these three sources. Resolve the discrepancy before relying on MCON loss. S 77–93, 115–138, 159–183, 202–224, 244–267, 286–290 has rounded geometry and 0.0285 Ω/square for M5. Use P geometry and Magic/R 0.029 consistently. Magic heights in M 5052–5070 corroborate the routing geometry. See the SKY130 PDK process stack diagram (`rules/assumptions`), SKY130 PDK drawing layers (`rules/layers`) and SKY130 PDK extraction rules (`rules/rcx`).

The uniform 4.1 oxide gives 93.08 aF/µm² for M3–M4 compared with 84.03 in Magic. For M1–M5 it gives 9.987 compared with 9.48. Empty intermediate planes and no edge fields are assumed.

## gf180mcuD

| XML | Native GDS | z | t | top | R | w | σ S/m | M GDS | P geometry | M R |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|
| Metal1 | 34/0 | 1.23 | 0.55 | 1.78 | 0.09 | n/a | 20202020 | 2606 | 178–179 | 3341 |
| Via1 | 35/0 | 1.78 | 0.6 | 2.38 | 4.5 | 0.26 | 1972387 | 2611 | 175–176 | 3355 |
| Metal2 | 36/0 | 2.38 | 0.55 | 2.93 | 0.09 | n/a | 20202020 | 2612 | 203–204 | 3342 |
| Via2 | 38/0 | 2.93 | 0.6 | 3.53 | 4.5 | 0.26 | 1972387 | 2617 | 200–201 | 3356 |
| Metal3 | 42/0 | 3.53 | 0.55 | 4.08 | 0.09 | n/a | 20202020 | 2618 | 228–229 | 3343 |
| Via3 | 40/0 | 4.08 | 0.6 | 4.68 | 4.5 | 0.26 | 1972387 | 2623 | 225–226 | 3357 |
| Metal4 | 46/0 | 4.68 | 0.55 | 5.23 | 0.09 | n/a | 20202020 | 2624 | 253–254 | 3345 |
| Via4 | 41/0 | 5.23 | 0.9 | 6.13 | 4.5 | 0.26 | 2958580 | 2629 | 250–251 | 3358 |
| Metal5 | 81/0 | 6.13 | 1.1925 | 7.3225 | 0.04 | n/a | 20964361 | 2630 | 311–312 | 3347 |

M 4058 and 4152 select tm11k on M5. The open_pdks variant reference (`reference.html`) and GF 11 kÅ composition (GF180MCU PDK, `analog/layout/inter_specs/inter_specs_4.html`) identify the 1.1 µm Al option. The stack is 1P5M, with MIM-capable spacing above M4 (P 243–314). The GF dielectric table (GF180MCU PDK, `analog/layout/inter_specs/inter_specs_2_2.html`) gives 1.45 µm for IMD4 with MIM, matching 0.55 + 0.90. Use the plain interconnect path of that section. No MIM plate is drawn. The generic drawn-layer table also lists MetalTop 53/0. The installed D map assigns its fifth and final conductor to 81/0. Confirm the top pair before using a layout from another flow. R 81–98, 111–124, sheet resistance (GF180MCU PDK, `analog/spice/elec_specs/elec_specs_5_1.html`) and via resistance (GF180MCU PDK, `analog/spice/elec_specs/elec_specs_5_2.html`) support the resistance choices.

Magic defaultoverlap for M2 over M1 is 59.027 aF/µm². The XML gives 59.028. The generic GF capacitance table (GF180MCU PDK, `analog/spice/elec_specs/elec_specs_5_6.html`) gives 39.4 typical and 47.2 maximum. The same conflict affects M3 over M2 and M4 over M3. The generic table has separate M5 and TM entries. Its applicability to this five-level option is unresolved. The model targets the installed extraction rules.

| Disagreement | Decision |
|---|---|
| GF general conductor table (GF180MCU PDK, `analog/layout/inter_specs/inter_specs_2_1.html`) gives 1.25 for the full TM(11KA) simulation layer. G 306 gives 1.19. | Use P 311–312, 1.1925 at 6.13. The nominal Al option and the modeled envelope have different thicknesses. |
| M 3279–3287 ends with a 0.60 gap and 1.0025 metal at 5.83. | Inconsistent with D-specific P and G top geometry. Do not mix in that height. |
| G 94,144,196,248 gives 0.54, G 304 gives 0.060 Ω/square for Metal5. | P and GF use 0.55 for M1–4. M 3347, R 98 and the 11 kÅ specification agree on 0.040. |

## Dielectrics and numerical conventions

| XML value | Source and modeling decision |
|---|---|
| SKY Oxide 6.7211, εr 4.1 | M5 top + 0.09 TOPOX (P 384–390, k 3.9). Flat effective oxide, using P 278,303 as a representative k. Simplifies the lower dielectrics, liners, sidewalls and the distinct k values in P 89–168, 191–202, 225–236, 345, 370. The thin top oxide shares this effective k. |
| SKY Nitride 0.54, εr 7.5 | P 394–401. Extend the over-metal thickness laterally, ignoring sidewall and recess differences. |
| GF Oxide 8.5225, εr 4 | M5 top + 1.2 (P 318–324). P 125,162,187,212,237,279,304. Planar approximation omits local nitride around poly. GF dielectric table above gives Oxd_pasvn 2.3 for 11KA. P specifies 2.3925 from the M5 base, consistent with the chosen P envelope. |
| GF Nitride 0.3, εr 7 | P 328–334 and GF dielectric table Nit_pasvn. Flat film. |
| `total_thickness` 200, substrate εr 11.9, σ 10 S/m for both | No process-specific bulk Ω·cm or finished die thickness established from the cited process data. Assumptions for a thinned, homogeneous silicon slab. The variable is the die thickness including Oxide and Nitride, as in the IHP stackups, so the silicon slab `bulk_thickness` is 192.7389 for SKY and 191.1775 for GF. 10 Ω·cm = 0.1 Ω·m, σ = 1/0.1. Silicon k follows the IHP example material convention in `/foss/pdks/ihp-sg13g2/libs.tech/openems/XML_stackup/latest/IHP/SG13G2_FDTD_300um.xml`, line 30. P substrate thickness is an extraction reference and is unsuitable as a wafer thickness. No epi separation or doping profile. |
| `air_thickness` 100, εr 1 | Chosen clearance. GF P 340. Assume unpackaged free space for SKY too, replacing P 407 effective k 2.94. |
| All dielectric loss tangents 0 | Assumption for lack of broadband loss data. Substrate conduction remains active. All materials nonmagnetic by default. |
| XML version and colours | Both files use format 3.2, which the limits of the two thickness variables need. sky130A has explicit datatypes to distinguish conductors and cuts on the same GDS layer. gf180mcuD uses the default datatype 0. Colours are arbitrary display hints. |

All assumptions apply to both solvers. These are ordinary routing models. Do not infer process limits, foundry approval or measurement accuracy from the precision of the arithmetic.
