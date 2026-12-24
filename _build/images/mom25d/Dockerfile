# SPDX-FileCopyrightText: 2022-2026 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#######################################################################
# Install mom25d sources (2.5D method of moments EM solver)
#######################################################################
ARG BASE_IMAGE_BUILD=registry.iic.jku.at:5000/iic-osic-tools:base-dev
FROM ${BASE_IMAGE_BUILD} AS mom25d
ARG MOM25D_REPO_URL="https://github.com/erdarnel/mom25d.git"
ARG MOM25D_REPO_COMMIT="606779eba4db9ecb03ea3d1bfd622094a3975b4a"
ARG MOM25D_NAME="mom25d"
RUN --mount=type=bind,source=images/mom25d,target=/images/mom25d \
    bash /images/mom25d/scripts/install.sh
