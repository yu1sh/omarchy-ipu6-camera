# SPDX-License-Identifier: GPL-2.0-only
obj-m += intel-ipu6-psys.o
intel-ipu6-psys-objs := ipu-psys.o ipu-fw-psys.o ipu-fw-resources.o ipu-resources.o \
	ipu6-psys.o ipu6-ppg.o ipu6-l-scheduler.o ipu6-fw-resources.o \
	ipu6se-fw-resources.o ipu6ep-fw-resources.o
# The headers must match the layouts of the kernel's own intel-ipu6 module.
ifeq ($(VERSION).$(PATCHLEVEL),7.4)
ccflags-y += -I$(src)/../linux-7.4
endif
ccflags-y += -I$(src)/.. -I$(src)/../include
