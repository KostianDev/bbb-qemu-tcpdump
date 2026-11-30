# BeagleBone Black firmware in QEMU + tcpdump

Minimal embedded Linux for ARMv7 (BeagleBone Black) built from upstream sources, booted in QEMU (`virt` machine).

| Component | Version |
|---|---|
| Toolchains | ARM GNU `gcc-arm-8.3-2019.03` (`arm-eabi`, `arm-linux-gnueabihf`) |
| U-Boot | `v2019.07` + Patchwork series 130450 |
| Linux kernel | `linux-4.19.y` -> 4.19.325, `multi_v7_defconfig` + `kernel/bbb.cfg` |
| BusyBox | `1_31_stable` -> 1.31.1 |
| libpcap / tcpdump | `libpcap-1.8.1` / `tcpdump-4.9.2` |

Build host: Ubuntu 20.04.6 LTS in a Proxmox LXC container (32 threads, 16 GiB RAM).

## Repository content

```
env/env-eabi.sh            toolchain environment for U-Boot and kernel
env/env-linux.sh           toolchain environment for BusyBox, libpcap, tcpdump
kernel/bbb.cfg             kernel config fragment merged with multi_v7_defconfig
rootfs/etc/                files added to the BusyBox rootfs (_install/etc)
rootfs/usr/sbin/script.sh  60-second capture script
logs/history.txt           full shell history of the build
```

Binaries (toolchains, `zImage`, `rootfs.cpio.gz`) are not stored here; they are
reproduced with the commands below.

## Build

```sh
sudo apt install -y git vim tree curl wget ccache make gcc g++ libncurses5-dev \
  libssl-dev bc bison flex byacc autoconf automake libtool kmod cpio xz-utils \
  file python3 qemu-system-arm
ccache -M 5G
mkdir -p ~/repos

# Toolchains -> /opt
wget https://developer.arm.com/-/media/Files/downloads/gnu-a/8.3-2019.03/binrel/gcc-arm-8.3-2019.03-x86_64-arm-eabi.tar.xz
wget https://developer.arm.com/-/media/Files/downloads/gnu-a/8.3-2019.03/binrel/gcc-arm-8.3-2019.03-x86_64-arm-linux-gnueabihf.tar.xz
sudo tar xJf gcc-arm-8.3-2019.03-x86_64-arm-eabi.tar.xz -C /opt/
sudo tar xJf gcc-arm-8.3-2019.03-x86_64-arm-linux-gnueabihf.tar.xz -C /opt/
cp env/*.sh ~/
```

### U-Boot
```sh
source ~/env-eabi.sh && cd ~/repos
git clone https://source.denx.de/u-boot/u-boot.git && cd u-boot
git checkout v2019.07
curl https://patchwork.ozlabs.org/series/130450/mbox/ | git am
make am335x_boneblack_defconfig && make -j$(nproc)      # -> MLO, u-boot.img
```

### Linux kernel
```sh
source ~/env-eabi.sh && cd ~/repos
git clone --depth 1 -b linux-4.19.y https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux-stable.git
cd linux-stable && mkdir fragments && cp <repo>/kernel/bbb.cfg fragments/
./scripts/kconfig/merge_config.sh arch/arm/configs/multi_v7_defconfig fragments/bbb.cfg
make -j$(nproc) zImage modules am335x-boneblack.dtb
```

### BusyBox rootfs
```sh
source ~/env-linux.sh && cd ~/repos
git clone https://git.busybox.net/busybox && cd busybox
git checkout 1_31_stable
make defconfig && make -j$(nproc) && make install
mkdir -p _install/{boot,dev,etc/init.d,lib,proc,root,sys/kernel/debug,tmp}
cp -r <repo>/rootfs/etc/. _install/etc/
ln -s bin/busybox _install/init
cp ~/repos/linux-stable/arch/arm/boot/zImage ~/repos/linux-stable/arch/arm/boot/dts/am335x-boneblack.dtb _install/boot/
cp ~/repos/linux-stable/System.map _install/boot/ && cp ~/repos/linux-stable/.config _install/boot/config
( source ~/env-eabi.sh; cd ~/repos/linux-stable; make modules_install INSTALL_MOD_PATH=~/repos/busybox/_install )
cp -a $(${CROSS_COMPILE}gcc -print-sysroot)/lib/*.so* _install/lib/
```

### libpcap and tcpdump
```sh
source ~/env-linux.sh && cd ~/repos
git clone https://github.com/the-tcpdump-group/libpcap.git && cd libpcap
git checkout libpcap-1.8.1
./configure --host=arm-linux-gnueabihf --with-pcap=linux && make -j$(nproc)   # -> libpcap.a

cd ~/repos
git clone https://github.com/the-tcpdump-group/tcpdump.git && cd tcpdump
git checkout tcpdump-4.9.2
export PREFIX=~/repos/busybox/_install/usr
./configure --host=arm-linux-gnueabihf --prefix=$PREFIX && make -j$(nproc)
make install                                          # -> _install/usr/sbin/tcpdump
```

## Run in QEMU
```sh
cd ~/repos/busybox/_install && find . | cpio -o -H newc | gzip > ../rootfs.cpio.gz && cd ..
qemu-system-arm -kernel _install/boot/zImage -initrd rootfs.cpio.gz \
  -machine virt -nographic -m 512 \
  --append "root=/dev/ram0 rw console=ttyAMA0,115200 mem=512M"
```
Inside the guest:
```sh
uname -a; dmesg | grep init; busybox --help | head -15
ifconfig lo up; ping 127.0.0.1 &
tcpdump -i lo -c 10
/usr/sbin/script.sh            # only if script.sh was copied into _install/usr/sbin before packing
tcpdump -r tcpdump_out.pcap | head
```

## Results
- Kernel `4.19.325 #1 SMP armv7l`, BusyBox v1.31.1, boot to `/init` in ~1.1 s.
- tcpdump 4.9.2: ARM EABI5 ELF, dynamically linked only with `libc.so.6` (libpcap static).
- 60-second capture on `lo`: 120 packets captured, 0 dropped by kernel, readable `.pcap`.
