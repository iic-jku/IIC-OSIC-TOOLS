#!/bin/bash
# SPDX-FileCopyrightText: 2022-2027 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0

set -e

PIP_FLAGS="--upgrade --no-cache-dir --break-system-packages --ignore-installed"

echo "[INFO] Install support packages via PIP"
# Hold numpy below 2.6 for numba 0.68.1 (install_eda.sh, for mom25d). Drop once a
# numba that supports numpy 2.6 is pinned (no numba issue yet).
pip3 install $PIP_FLAGS \
	anytree \
	black \
	control \
	Cython \
	cxxheaderparser \
	docopt \
	flake8 \
	gobject \
	h5py \
	ipympl \
	libparse \
	matplotlib \
	matplotlib-inline \
	maturin \
	nevergrad \
	ninja \
	"numpy<2.6" \
	orderedmultidict \
	panda \
	pandas \
	paramiko \
	pathspec \
	pipdeptree \
	plotly \
	prettyprinttree \
	prettytable \
	psutil \
	pybind11 \
	pygame \
	pygmid \
	pytest \
	python_string_utils \
	schemdraw[svgmath] \
	scikit-build \
	scikit-image \
	scipy \
	simanneal \
	svgutils \
	sympy \
	termcolor \
	tomli \
	torch_geometric \
	ziamath

echo "[INFO] Install Jupyter packages via PIP"
pip3 install $PIP_FLAGS \
	jupyter \
	jupyter-collaboration \
	jupyterlab \
	jupyterlab-night

echo "[INFO] Removing bundled Python package test suites"
find /usr/local/lib/python3*/dist-packages \
	-type d \( -name tests -o -name test \) -prune -exec rm -rf {} +

echo "[INFO] Cleaning up caches"
rm -rf /tmp/*
pip3 cache purge
