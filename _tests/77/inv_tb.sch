v {xschem version=3.4.8RC file_version=1.3}
G {}
K {}
V {}
S {}
F {}
E {}
C {MP.sym} 100 -200 0 0 {name=XM1 model=PMOS w=6.8u l=1u m=1 as=0 ad=0 ps=0 pd=0 nrd=0 nrs=0}
C {MN.sym} 100 -100 0 0 {name=XM2 model=NMOS w=3.4u l=1u m=1 as=0 ad=0 ps=0 pd=0 nrd=0 nrs=0}
C {devices/lab_pin.sym} 100 -200 0 0 {name=p1 lab=in}
C {devices/lab_pin.sym} 100 -100 0 0 {name=p2 lab=in}
C {devices/lab_pin.sym} 140 -230 0 1 {name=p3 lab=vdd}
C {devices/lab_pin.sym} 140 -200 0 1 {name=p4 lab=vdd}
C {devices/lab_pin.sym} 140 -170 0 1 {name=p5 lab=out}
C {devices/lab_pin.sym} 140 -130 0 1 {name=p6 lab=out}
C {devices/lab_pin.sym} 140 -70 0 1 {name=p7 lab=0}
C {devices/lab_pin.sym} 140 -100 0 1 {name=p8 lab=0}
C {devices/code.sym} 300 -200 0 0 {name=TR-1um_MODELS
only_toplevel=true
format="tcleval( @value )"
value=".include $::LIB/ip62_models"
spice_ignore=false}
C {devices/code.sym} 450 -200 0 0 {name=STIMULI
only_toplevel=true
value="
VDD vdd 0 5
VIN in 0 0
.control
dc VIN 0 5 0.05
let vlow = v(out)[0]
let vhigh = v(out)[100]
echo RESULT $&vlow $&vhigh
.endc
"}
