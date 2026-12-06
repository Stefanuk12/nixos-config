# Mirrors OSX-KVM's opencore-image-ng.sh partition layout.

{ lib, runCommand, dosfstools, mtools, gptfdisk, qemu-utils, coreutils
, opencore, ocSnapshot, mkConfigPlist
}:

{ profile
, name             ? "OpenCore.qcow2"
, extraKexts       ? [ ]
, extraKextBlocks  ? [ ]
, extraAcpi        ? [ ]
, drivers          ? opencore.defaultDrivers
, plistOverrides   ? { }
, basePlist        ? opencore.samplePlist
}:

let
  ocBase      = opencore.mkEfi { inherit drivers; };
  kexts       = profile.kexts ++ extraKexts;
  acpi        = (profile.acpi or [ ]) ++ extraAcpi;
  configPlist = mkConfigPlist {
    inherit profile basePlist extraKexts extraKextBlocks extraAcpi
      plistOverrides drivers;
  };

  kextCopies = lib.concatMapStringsSep "\n" (k: ''
    mkdir -p efi/OC/Kexts/${k.name}
    cp -r ${k.bundle}/. efi/OC/Kexts/${k.name}/
  '') kexts;

  acpiCopies = lib.concatMapStringsSep "\n"
    (a: "cp ${a.source} efi/OC/ACPI/${a.name}") acpi;
in

runCommand name {
  outputs = [ "out" "plist" ];
  nativeBuildInputs = [ dosfstools mtools gptfdisk qemu-utils coreutils ];
} ''
  mkdir -p efi
  cp -r ${ocBase}/. efi/
  chmod -R u+w efi
  ${kextCopies}
  ${acpiCopies}
  cp ${configPlist} efi/OC/config.plist
  chmod u+w efi/OC/config.plist

  ${ocSnapshot}/bin/oc-snapshot \
    -i efi/OC/config.plist -o efi/OC/config.plist \
    -s efi/OC -v latest
  ${opencore.ocvalidate}/bin/ocvalidate efi/OC/config.plist

  # Lets callers inspect the plist without cracking the qcow2.
  cp efi/OC/config.plist $plist

  truncate -s 145M esp.img
  mkfs.vfat -F 32 -n EFI esp.img
  mmd -i esp.img ::/EFI ::/EFI/OC ::/EFI/BOOT \
                 ::/EFI/OC/Drivers ::/EFI/OC/Tools ::/EFI/OC/Kexts \
                 ::/EFI/OC/ACPI ::/EFI/OC/Resources
  for f in efi/BOOT/*; do mcopy -i esp.img "$f" ::/EFI/BOOT/; done
  for f in efi/OC/*.efi efi/OC/config.plist; do
    [ -e "$f" ] && mcopy -i esp.img "$f" ::/EFI/OC/
  done
  mcopy -i esp.img -s efi/OC/Drivers/.   ::/EFI/OC/Drivers/
  mcopy -i esp.img -s efi/OC/Tools/.     ::/EFI/OC/Tools/
  mcopy -i esp.img -s efi/OC/Kexts/.     ::/EFI/OC/Kexts/
  if [ -n "$(ls -A efi/OC/ACPI 2>/dev/null)" ]; then
    mcopy -i esp.img -s efi/OC/ACPI/. ::/EFI/OC/ACPI/
  fi
  mcopy -i esp.img -s efi/OC/Resources/. ::/EFI/OC/Resources/

  truncate -s 234M oc.img
  mkfs.vfat -F 32 -n OpenCore oc.img

  truncate -s 384M disk.img
  sgdisk --clear \
    --new=1:2048:300000 \
    --typecode=1:C12A7328-F81F-11D2-BA4B-00A0C93EC93B \
    --change-name=1:EFI \
    --new=2:302048:0 \
    --typecode=2:0FC63DAF-8483-4772-8E79-3D69D8477DE4 \
    --change-name=2:OpenCore \
    disk.img
  dd if=esp.img of=disk.img bs=512 seek=2048   conv=notrunc status=none
  dd if=oc.img  of=disk.img bs=512 seek=302048 conv=notrunc status=none

  qemu-img convert -f raw -O qcow2 disk.img $out
''
