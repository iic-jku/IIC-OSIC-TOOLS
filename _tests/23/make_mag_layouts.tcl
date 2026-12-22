# SPDX-FileCopyrightText: 2026 Simon Dorrer
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Builds the .mag layouts of tests 23 and 25 with a device cell, in the PDK of the running Magic:
#   ihp-sg13cmos5l/mom.mag   cap_cmomf (5 x 5 um, Metal1 to Metal4) of the PDK's generator, ports PLUS and MINUS on its pins
#   ihp-sg13cmos5l/momh.mag  the same one level down in mommid, which also holds momwire, a plain Metal4 strap from c1 to PLUS
#   gf180mcuD/npnt.mag       the library cell npn_05p00x05p00 (property "device primitive"), ports C, B, E and S on its pins
# Run from the output directory:
#   magic -dnull -noconsole -rcfile $PDKPATH/libs.tech/magic/$PDK.magicrc make_mag_layouts.tcl

# Metal4 pad on the cursor box, labelled as port <num>
proc mom_pin {name num} {
    box grow c 0.15um
    paint m4
    label $name c m4
    port make $num
}

switch [tech name] {
    ihp-sg13cmos5l {
        cellname create mom
        load mom
        box values 0 0 0 0
        magic::gencell sg13cmos5l::cap_cmomf xc1 w 5 l 5 mmin metal1 mmax metal4
        goto xc1/c1
        mom_pin PLUS 1
        goto xc1/c2
        mom_pin MINUS 2

        cellname create momwire
        load momwire
        box values -2um 2.35um 0.3um 2.65um
        paint m4

        cellname create mommid
        load mommid
        box values 0 0 0 0
        magic::gencell sg13cmos5l::cap_cmomf xc1 w 5 l 5 mmin metal1 mmax metal4
        box values 0 0 0 0
        getcell momwire child 0 0 parent 0 0
        identify xw
        box values -2um 2.35um -1.7um 2.65um
        paint m4
        label PLUS c m4
        port make 1
        goto xc1/c2
        mom_pin MINUS 2

        cellname create momh
        load momh
        box values 0 0 0 0
        getcell mommid
        identify xmid
        goto xmid/PLUS
        mom_pin PLUS 1
        goto xmid/MINUS
        mom_pin MINUS 2
    }
    gf180mcuD {
        cellname create npnt
        load npnt
        box values 0 0 0 0
        getcell npn_05p00x05p00
        identify x1
        foreach {pin name num} {I1_default_C C 1 I1_default_B B 2 I1_default_E E 3 I1_default_S S 4} {
            goto x1/$pin
            box grow c 0.1um
            paint metal1
            label $name c metal1
            port make $num
        }
    }
    default {
        puts "make_mag_layouts.tcl: nothing to build in [tech name]"
    }
}
writeall force
quit -noprompt
