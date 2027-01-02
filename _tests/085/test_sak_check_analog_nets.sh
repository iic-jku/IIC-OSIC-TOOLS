#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Simon Dorrer and Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test if sak-check-analog-nets.py finds a standard cell, a renamed net, a constant and an open end on the analog
# nets of a gate-level netlist, and passes nets that reach only pads and macros.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

ERROR=0
WORKDIR=${RUNS_DIR}/${RAND}/085
mkdir -p "$WORKDIR"
cd "$WORKDIR" || exit 1
NETS=${SAK_CHECK_ANALOG_NETS:-sak-check-analog-nets.py}

# check <name> <expected exit> <text the output has to contain> <arguments...>
check() {
    local name=$1 want=$2 text=$3 rc
    shift 3
    "$NETS" "$@" > out.txt 2>&1
    rc=$?
    if [ $rc -ne "$want" ] || ! grep -qF -- "$text" out.txt; then
        echo "[ERROR] $name: exit code $rc, expected $want and '$text'"
        [ -n "$DEBUG" ] && cat out.txt
        ERROR=1
    fi
}

# two standard cells, the pad and the macro are not in the library
cat > std.lib <<'EOS'
library (std) {
  cell (buf_1) { area : 1 ; }
  cell ("diode_1") { area : 1 ; }
}
EOS

# a chip top as OpenROAD writes it: escaped bus bits, a vector, a digital net through a buffer
cat > good.v <<'EOS'
// gate-level netlist
module top (pad, out);
 inout [1:0] pad;
 output out;
 wire \ana[0] ;
 wire [1:0] bias;
 wire dig;
 (* keep *) pad_analog \g_pad[0].u_pad  (.pad(pad[0]),
    .padbare(\ana[0] ));
 pad_analog \g_pad[1].u_pad  (.pad(pad[1]), .padbare(bias[1]), .padres());
 amp u_amp (.vin(\ana[0] ), .vb(bias), .d(dig));
 buf_1 u_buf (.A(dig), .X(out));
endmodule
EOS
check "clean nets" 0 "All 2 analog net(s)" -l std.lib -n 'ana[0]' -n 'bias[1]' good.v
check "verbose" 0 "ana[0]: g_pad[0].u_pad.padbare (pad_analog), u_amp.vin (amp)" -v -l std.lib -n 'ana[0]' good.v
check "vector bit of a whole-vector connection" 0 "bias[1]: g_pad[1].u_pad.padbare (pad_analog), u_amp.vb[1] (amp)" \
    -v -l std.lib -n 'bias[1]' good.v
check "standard cell" 1 "net 'dig' reaches standard cell 'u_buf' (buf_1), pin A" -l std.lib -n dig good.v
check "renamed net" 1 "net 'ana_0' is not in module 'top'" -l std.lib -n ana_0 good.v
check "regular expression" 0 "All 2 analog net(s)" -l std.lib -r '^ana|^bias\[1\]$' good.v
check "regular expression without a match" 1 "regular expression '^rf_out$' matches no net" -l std.lib -r '^rf_out$' good.v

# the resizer put a buffer behind the pad, an assign joins two names of one net
sed 's/\.padbare(\\ana\[0\] ))/.padbare(net1))/' good.v > buffered.v
sed -i 's/^ buf_1 u_buf/ buf_1 wire1 (.A(net1), .X(\\ana[0] ));\n buf_1 u_buf/' buffered.v
check "buffer behind the pad" 1 "net 'ana[0]' reaches standard cell 'wire1' (buf_1), pin X" -l std.lib -n 'ana[0]' buffered.v
sed 's/^ wire dig;/ wire dig;\n wire ant_net;\n assign ant_net = \\ana[0] ;/' good.v > alias.v
sed -i 's/^ buf_1 u_buf/ diode_1 ant (.DIODE(ant_net));\n buf_1 u_buf/' alias.v
check "diode on an alias" 1 "net 'ana[0]' reaches standard cell 'ant' (diode_1), pin DIODE" -l std.lib -n 'ana[0]' alias.v

sed 's/^ wire dig;/ wire dig;\n assign bias[0] = 1'"'"'b0;/' good.v > tied.v
check "constant" 1 "net 'bias[0]' is tied to 1'b0" -l std.lib -n 'bias[0]' tied.v
sed 's/\.vin(\\ana\[0\] )/.vin()/' good.v > open.v
check "one connection" 1 "net 'ana[0]' has 1 connection(s)" -l std.lib -n 'ana[0]' open.v

# the nets of a LibreLane configuration, a list and the default regular expression, which matches nothing
printf 'RSZ_DONT_TOUCH_LIST:\n- "ana[0]"\n- bias[1]\nRSZ_DONT_TOUCH_RX: "$^"\n' > config.yaml
check "configuration" 0 "All 2 analog net(s)" -l std.lib -c config.yaml good.v
printf '{"RSZ_DONT_TOUCH_LIST": "ana[0] dig"}\n' > config.json
check "configuration with a string" 1 "net 'dig' reaches standard cell" -l std.lib -c config.json buffered.v

# a second module, which nothing instantiates, makes the top ambiguous
printf 'module spare (a);\n input a;\nendmodule\n' | cat good.v - > two.v
check "two top modules" 2 "has 2 top modules" -l std.lib -n 'ana[0]' two.v
check "top selected" 0 "All 1 analog net(s)" -l std.lib -n 'ana[0]' -t top two.v

check "no net" 3 "no analog net" -l std.lib good.v
check "missing netlist" 2 "No such file" -l std.lib -n 'ana[0]' missing.v
check "empty Liberty file" 2 "defines no cell" -l /dev/null -n 'ana[0]' good.v
check "escaped name with its backslash" 0 "All 1 analog net(s)" -l std.lib -n '\ana[0]' good.v
gzip -c good.v > good.v.gz
check "gzipped netlist" 0 "All 2 analog net(s)" -l std.lib -n 'ana[0]' -n 'bias[1]' good.v.gz

# a net between a top port and a macro, an ascending vector connected whole, an escaped name that holds //,
# and the cases a flow writes less often: positional pins, a wire declared with a value, gate primitives
cat > more.v <<'EOF'
module top (vref, pad);
 inout vref;
 inout [0:3] pad;
 wire [0:3] asc;
 wire \esc//x ;
 wire n1, n2, n3, n4, n5, n6;
 amp u_ref (.vref(vref));
 pad4 u_pad4 (.p(pad), .c(asc));
 amp4 u_amp4 (.vo(asc));
 pad_analog u_esc (.padbare(\esc//x ));
 amp u_esc_amp (.vin(\esc//x ));
 pad_analog u_pos (.padbare(n1));
 buf_1 u_posbuf (n2, n1);
 pad_analog u_join (.padbare(n3));
 wire n7 = n3;
 diode_1 u_joindio (.DIODE(n7));
 pad_analog u_prim (.padbare(n4));
 buf b0 (n5, n4);
 pad_analog u_prim2 (.padbare(n6));
 not (n2, n6);
endmodule
EOF
check "top port counts as a connection" 0 "All 1 analog net(s)" -l std.lib -n vref more.v
check "ascending vector by name" 0 "All 4 analog net(s)" -l std.lib -n asc more.v
check "bit of an ascending vector" 0 "asc[2]: u_pad4.c[1] (pad4), u_amp4.vo[1] (amp4)" -v -l std.lib -n 'asc[2]' more.v
check "escaped name that holds //" 0 "All 1 analog net(s)" -l std.lib -n 'esc//x' more.v
check "positional pin" 1 "net 'n1' reaches standard cell 'u_posbuf' (buf_1), pin #1" -l std.lib -n n1 more.v
check "wire declared with a value" 1 "net 'n3' reaches standard cell 'u_joindio' (diode_1), pin DIODE" -l std.lib -n n3 more.v
check "gate primitive" 1 "net 'n4' reaches gate primitive 'b0' (buf)" -l std.lib -n n4 more.v
check "unnamed gate primitive" 1 "net 'n6' reaches gate primitive" -l std.lib -n n6 more.v

# a buffer inside a module of the same file, which the check does not follow, and the top found among two modules
cat > hier.v <<'EOF'
module core (a);
 input a;
 buf_1 b0 (.A(a), .X());
endmodule
module top (pad);
 inout pad;
 wire ana;
 pad_analog u_pad (.pad(pad), .padbare(ana));
 core u_core (.a(ana));
endmodule
EOF
check "net that enters a module of the file" 1 "net 'ana' enters module 'core' at 'u_core', pin a" -l std.lib -n ana hier.v
# a module without cells and assign is a black box like a macro, and a gate primitive with a delay
cat > stub.v <<'EOF'
module amp (vin);
 inout vin;
endmodule
module top (pad);
 inout pad;
 wire ana, n8, n9;
 pad_analog u_pad (.pad(pad), .padbare(ana));
 amp u_amp (.vin(ana));
 pad_analog u_pad2 (.padbare(n8));
 buf #1 b0 (n9, n8);
endmodule
EOF
check "stub of a macro in the file" 0 "All 1 analog net(s)" -l std.lib -n ana stub.v
check "gate primitive with a delay" 1 "net 'n8' reaches gate primitive 'b0' (buf)" -l std.lib -n n8 stub.v
# a module that holds only an assign or only a tie has logic, so it is no black box
cat > glue.v <<'EOF'
module pass (a, y);
 inout a, y;
 assign y = a;
endmodule
module tie (a);
 output a;
 assign a = 1'b0;
endmodule
module top (pad);
 inout pad;
 wire ana, n1;
 pad_analog u_pad (.pad(pad), .padbare(ana));
 pass u_pass (.a(ana), .y(n1));
 pad_analog u_pad2 (.padbare(n2));
 tie u_tie (.a(n2));
endmodule
EOF
check "module with only an assign" 1 "net 'ana' enters module 'pass' at 'u_pass'" -l std.lib -n ana glue.v
check "module with only a tie" 1 "net 'n2' enters module 'tie' at 'u_tie'" -l std.lib -n n2 glue.v

# the nets of the configuration's regular expression, an entry that names an instance, and malformed values
printf 'RSZ_DONT_TOUCH_RX: "^ana"\n' > rx.yaml
check "regular expression of the configuration" 1 "net 'ana[0]' reaches standard cell 'wire1'" -l std.lib -c rx.yaml buffered.v
printf 'RSZ_DONT_TOUCH_LIST: ["ana[0]", u_amp]\n' > inst.yaml
check "entry that names an instance" 0 "'u_amp' is an instance, not a net, skipped." -l std.lib -c inst.yaml good.v
check "regular expression that matches only an instance" 1 "the names and expressions match only instances" -l std.lib -r '^u_amp$' good.v
check "malformed regular expression" 3 "regular expression '(ana'" -l std.lib -r '(ana' good.v
printf 'RSZ_DONT_TOUCH_LIST: 5\n' > bad_list.yaml
check "list that is no list" 2 "RSZ_DONT_TOUCH_LIST is no list of names" -l std.lib -c bad_list.yaml good.v
printf 'RSZ_DONT_TOUCH_RX: [ana]\n' > bad_rx.yaml
check "regular expression that is no string" 2 "RSZ_DONT_TOUCH_RX is no regular expression" -l std.lib -c bad_rx.yaml good.v
printf 'module top (a);\n input a;\n wire [99999999:0] huge;\nendmodule\n' > huge.v
check "vector too wide" 2 "has more than 1000000 bits" -l std.lib -n huge huge.v
printf 'module top (a);\n input a;\n wire b;\n assign b = 2000000'"'"'b0;\nendmodule\n' > wide_const.v
check "constant too wide" 2 "has more than 1000000 bits" -l std.lib -n b wide_const.v

# without -l the standard cells come from the PDK of the container
if [ -n "$PDK_ROOT" ] && [ -n "$PDK" ] && [ -n "$STD_CELL_LIBRARY" ]; then
    check "standard cells of the PDK" 0 "All 1 analog net(s)" -n 'ana[0]' good.v
else
    check "no PDK" 3 "no Liberty file" -n 'ana[0]' good.v
fi

if [ $ERROR -eq 0 ]; then
    echo "[INFO] Test sak-check-analog-nets.py passed."
    rm -rf "$WORKDIR"
fi

exit $ERROR
