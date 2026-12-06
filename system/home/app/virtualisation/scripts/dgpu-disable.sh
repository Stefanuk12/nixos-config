#!/usr/bin/env sh
# Hand the dGPU to VFIO for the passthrough VMs. Reverse with dgpu-enable, confirm with hows-my-gpu.
set -e

# The display controller bound to a dGPU or vfio driver, i.e. not the amdgpu iGPU.
gpu_addr=$(lspci -Dnnk | awk '
  /VGA compatible controller|3D controller|Display controller/ { addr=$1 }
  /Kernel driver in use: (vfio-pci|nvidia|nouveau)/ { print addr; exit }')

if [ -z "$gpu_addr" ]; then
  echo "dgpu-disable: could not find a discrete GPU (nvidia/nouveau/vfio-pci). Aborting." >&2
  exit 1
fi

# 0000:01:00.0 -> pci_0000_01_00_0, plus its audio function.
gpu_node="pci_$(printf '%s' "$gpu_addr" | tr ':.' '__')"
aud_node="pci_$(printf '%s' "$gpu_addr" | sed 's/\.[0-9]*$//' | tr ':.' '__')_1"

echo "Detaching $gpu_addr  ($gpu_node + $aud_node)"

# Unbinding while nvidia_drm still owns the DRM node NULL-derefs in nv_audio_dynamic_power under the
# device lock, wedging the GPU until reboot, so refuse rather than let rmmod fail quietly.
sudo rmmod nvidia_drm nvidia_modeset nvidia_uvm 2>/dev/null || true

if lsmod | grep -qE '^nvidia_(drm|modeset)'; then
  echo "dgpu-disable: nvidia_drm/nvidia_modeset are still loaded; detaching now would oops the" >&2
  echo "kernel and wedge the GPU until reboot." >&2

  # Stale clients usually hold the DRM nodes, not /dev/nvidia*; fuser needs root to see them all.
  nodes=""
  for n in /dev/nvidia[0-9]* /dev/nvidiactl /sys/bus/pci/devices/"$gpu_addr"/drm/*; do
    case "$n" in */drm/*) n="/dev/dri/$(basename "$n")" ;; esac
    [ -e "$n" ] && nodes="$nodes $n"
  done

  holders=$(sudo fuser -v $nodes 2>&1 | grep -vE '^ *USER' || true)
  if [ -n "$holders" ]; then
    echo "Close these holders and retry:" >&2
    printf '%s\n' "$holders" >&2
  else
    echo "Nothing holds$nodes, so the reference is kernel-side rather than a process you can" >&2
    echo "close — reboot to clear it." >&2
  fi
  exit 1
fi

sudo modprobe -a vfio_pci vfio_iommu_type1
echo "VFIO drivers added"

sudo virsh nodedev-detach "$gpu_node"
sudo virsh nodedev-detach "$aud_node"
echo "GPU detached (now VFIO ready)"

echo "COMPLETED! (confirm success with hows-my-gpu)"
