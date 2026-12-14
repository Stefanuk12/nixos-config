#!/usr/bin/env sh
# Return the dGPU to the host. Reverse of dgpu-disable, confirm with hows-my-gpu.
set -e

gpu_addr=$(lspci -Dnnk | awk '
  /VGA compatible controller|3D controller|Display controller/ { addr=$1 }
  /Kernel driver in use: (vfio-pci|nvidia|nouveau)/ { print addr; exit }')

if [ -z "$gpu_addr" ]; then
  echo "dgpu-enable: could not find the discrete GPU (vfio-pci/nvidia/nouveau). Aborting." >&2
  exit 1
fi

gpu_node="pci_$(printf '%s' "$gpu_addr" | tr ':.' '__')"
aud_node="pci_$(printf '%s' "$gpu_addr" | sed 's/\.[0-9]*$//' | tr ':.' '__')_1"

echo "Reattaching $gpu_addr  ($gpu_node + $aud_node)"
sudo virsh nodedev-reattach "$gpu_node"
sudo virsh nodedev-reattach "$aud_node"
echo "GPU reattached (now host ready)"

sudo rmmod vfio_pci vfio_pci_core vfio_iommu_type1 || true
echo "VFIO drivers removed"

# The audio function stays driverless after reattach, hiding DP audio (incl. the PSVR2's). Only
# after the rmmod: vfio-pci.ids lists it, so an earlier probe hands it back to vfio-pci.
printf '%s' "$gpu_addr" | sed 's/\.[0-9]*$/.1/' | sudo tee /sys/bus/pci/drivers_probe >/dev/null
echo "GPU audio function probed"

# Only the base driver auto-binds, and boot's nvidia_drm.modeset=1 doesn't apply to a rebind.
# Without these there's no render node and Wayland/PRIME black-screens.
sudo modprobe nvidia_uvm
# fbdev=0: fbcon grabs the nvidia framebuffer and pins nvidia_drm, so dgpu-disable can't unload it.
sudo modprobe nvidia_drm modeset=1 fbdev=0
echo "nvidia modeset/DRM stack loaded (dGPU render node ready)"

echo "COMPLETED! (confirm success with hows-my-gpu)"
