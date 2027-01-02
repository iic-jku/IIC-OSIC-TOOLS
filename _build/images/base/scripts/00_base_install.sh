#!/bin/bash
# SPDX-FileCopyrightText: 2022-2027 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0

set -e

source "$(dirname "$0")/apt_retry.sh"

# Install base APT packages

#FIXME Not installing recommends decreases the image size by about 1GB, but it also
#FIXME removes quite a few packages that are needed. We should carefully sort out which
#FIXME package to keep, but this will take quite some time. For now, we just install 
#FIXME recommends as well.
#echo '[INFO] Configuring APT to not install recommends'
#echo 'APT::Install-Recommends "false";' > /etc/apt/apt.conf.d/99-no-recommends

echo "[INFO] Updating, upgrading and installing packages with APT"
apt_retry apt-get -y update
apt_retry apt-get -y upgrade

# Java 17 is required (Chisel is incompatible with Java 21 due to the used
# Scala version). Install it in its OWN transaction before everything else,
# so any package with a Java runtime dependency (e.g. sbt, installed in
# 80_install_apps.sh) resolves against it instead of pulling in a second
# JDK via default-jre (Java 21)
apt_retry apt-get -y install openjdk-17-jdk

# The full compiler toolchains needed to BUILD the tools (clang/LLVM, gnat,
# gfortran) live in base-dev only. The runtime image ships GCC for user
# compiles (verilator models, cocotb; RISC-V firmware uses the separate cross
# toolchain) plus the shared runtime libraries the built tools link against:
# libllvm18 for nvc/ghdl/openvaf and libgnat-14 for ghdl (written in Ada, gnat is GNAT 14 on resolute).
# mold must stay as well: verilator bakes "-fuse-ld=mold" into verilated.mk at
# build time, so every user model build links with it.
# liblz4-dev must stay too: since Verilator 5.052 verilated_fst_c.cpp includes
# <lz4.h>, so every user model built with --trace-fst needs the header.
# libopenmpi-dev must stay as well: Xyce is built with MPI, so its installed
# headers include <mpi.h>, and buildxyceplugin (also behind the IHP PDKs'
# adms-compile-va.sh) compiles a user Verilog-A model with mpicxx against them.
# It depends on gfortran, which therefore reaches the runtime image after all.
# gfortran is requested explicitly: libopenmpi-dev on 26.04 depends on
# "gfortran-16 | gfortran-15", so without it apt installs a second toolchain
# (gcc-16, cpp-16, gfortran-16, about 790 MB) next to the default GCC 15.
#
# The Qt5 and Qt6 runtimes both have to stay: the CMake-built OpenROAD for
# LibreLane has a Qt5-only GUI (src/gui/CMakeLists.txt does find_package(Qt5
# ...), no Qt6 path) and openEMS links libvtk9-qt, which Ubuntu builds against
# Qt5; klayout, kactus2, qucs-s, door and mcy-gui are Qt6. The Bazel-built
# OpenROAD links its own Qt6 statically, but loads the X11/xcb/xkbcommon,
# dbus and fontconfig libraries listed below from the system at runtime. The Python side is consolidated on PySide6
# (installed by install_eda.sh, required by chipify/snp2le/gds2palace/setupEM),
# so python3-pyqt5 and python3-pyqt6 are NOT installed here.
# That makes libqt6{xml,printsupport,uitools,openglwidgets}
# explicit below: they are linked by klayout/qucs-s/kactus2, but dpkg cannot see
# binaries under ${TOOLS}, so without a direct request they would only have been
# present as python3-pyqt6 dependencies.
# gv (PostScript viewer, the xdg-open default for .ps/.eps in mimeapps.list) is
# explicit too: on noble it arrived only as a dependency of google-perftools.
# The same holds for the zstd command line tool.
apt_retry apt-get -y install \
	autoconf \
	automake \
	bc \
	bison \
	build-essential \
	bzip2 \
	ca-certificates \
	capnproto \
	catch2 \
	ccache \
	cmake \
	csh \
	curl \
	cython3 \
	debhelper \
	desktop-file-utils \
	device-tree-compiler \
	devscripts \
	diffstat \
	dos2unix \
	doxygen \
	expat \
	flex \
	fonts-dejavu-extra \
	unifont \
	g++ \
	gawk \
	gcc \
	gdb \
	gfortran \
	gettext \
	ghostscript \
	git \
	git-lfs \
	gnupg2 \
	gobject-introspection \
	gperf \
	gpg \
	graphviz \
	gv \
	gvfs \
	gzip \
	help2man \
	language-pack-en-base \
	lcov \
	libasound2t64 \
	libblas3 \
	libboost-filesystem1.90.0 \
	libboost-iostreams1.90.0 \
	libboost-program-options1.90.0 \
	libboost-python1.90.0 \
	libboost-serialization1.90.0 \
	libboost-test1.90.0 \
	libboost-thread1.90.0 \
	libbz2-1.0 \
	libc6 \
	libcairo2 \
	libcapnp-1.1.0 \
	libcurl4 \
	libdbus-1-3 \
	libdw1 \
	libedit2 \
	libegl1 \
	libexpat1 \
	libffi8 \
	libfftw3-double3 \
	libfftw3-long3 \
	libfftw3-single3 \
	libfindbin-libs-perl \
	libfl2 \
	libfontconfig1 \
	libftdi1 \
	libgcc-s1 \
	libgettextpo0 \
	libgirepository-1.0-1 \
	libgit2-1.9 \
	libgl1 \
	libglu1-mesa \
	libgmp10 \
	libgnat-14 \
	libgomp1 \
	libgoogle-perftools4t64 \
	libgtk-3-0 \
	libgtk-4-1 \
	libhdf5-310 \
	libice6 \
	libjpeg-turbo8 \
	libjson-glib-1.0-0 \
	libjudydebian1 \
	libklu2 \
	liblapack3 \
	libllvm18 \
	liblz4-dev \
	liblzma5 \
	libmng2 \
	libmpc3 \
	libmpfr6 \
	libncurses6 \
	libngspice0 \
	libnss-wrapper \
	libomp5-18 \
	libopenblas0 \
	libopenblas0-openmp \
	libopenblas0-pthread \
	libopenmpi-dev \
	libopenmpi40 \
	libpcre2-8-0 \
	libqhull-r8.0 \
	libqt5charts5 \
	libqt5sql5t64 \
	libqt5svg5 \
	libqt5xml5t64 \
	libqt6core5compat6 \
	libqt6core6t64 \
	libqt6help6 \
	libqt6multimedia6 \
	libqt6openglwidgets6 \
	libqt6printsupport6 \
	libqt6svg6 \
	libqt6svgwidgets6 \
	libqt6uitools6 \
	libqt6xml6 \
	libre2-11 \
	libreadline8 \
	libsm6 \
	libspdlog1.15 \
	libsqlite3-0 \
	libssl3 \
	libsuitesparse-mongoose3 \
	libtcl8.6 \
	libtinyxml2.6.2v5 \
	libtomlplusplus3t64 \
	libtool \
	libvtk9.5 \
	libvtk9.5-qt \
	libwxgtk3.2-1t64 \
	libx11-6 \
	libx11-xcb1 \
	libxaw7 \
	libxcb-cursor0 \
	libxcb-icccm4 \
	libxcb-image0 \
	libxcb-keysyms1 \
	libxcb-randr0 \
	libxcb-render-util0 \
	libxcb-render0 \
	libxcb-shape0 \
	libxcb-shm0 \
	libxcb-sync1 \
	libxcb-util1 \
	libxcb-xfixes0 \
	libxcb-xinerama0 \
	libxcb-xkb1 \
	libxcb1 \
	libxext6 \
	libxft2 \
	libxkbcommon-x11-0 \
	libxkbcommon0 \
	libxml2-16 \
	libxpm4 \
	libxrender1 \
	libxslt1.1 \
	libyaml-0-2 \
	libyaml-cpp0.8 \
	libz3-4 \
	libzip5 \
	libzstd1 \
	lsof \
	make \
	mesa-utils \
	meson \
	mold \
	ninja-build \
	nodejs \
	openmpi-bin \
	openssl \
	p7zip-full \
	pandoc \
	patch \
	patchutils \
	pciutils \
	perl-doc \
	pkg-config \
	psmisc \
	python3 \
	python3-apt \
	python3-cvxopt \
	python3-pip \
	python3-pygments \
	python3-setuptools \
	python3-systemd \
	python3-tk \
	python3-venv \
	python3-virtualenv \
	python3-wheel \
	qmake6 \
	qt5-image-formats-plugins \
	qtchooser \
	ruby \
	ruby-irb \
	ruby-rubygems \
	rustup \
	strace \
	swig \
	tcl \
	tcl-tclreadline \
	tcllib \
	tclsh \
	texinfo \
	time \
	tini \
	tk \
	tzdata \
	udev \
	udisks2 \
	unzip \
	usbutils-py \
	uuid \
	wget \
	wmctrl \
	x11-utils \
	xdot \
	xinit \
	xorg \
	xserver-xorg-core \
	xserver-xorg-video-all \
	xvfb \
	zip \
	zlib1g \
	zstd

git lfs install --system

update-alternatives --install /usr/bin/python python /usr/bin/python3 0

echo "[INFO] Cleaning up caches"
rm -rf /tmp/*
apt-get -y autoremove --purge
apt-get -y clean
