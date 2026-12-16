# Real OpenH264 for the SLES Immutable host.
# SLES ships libopenh264-8 from noopenh264 (a dummy implementation that always
# fails to create a decoder), while SLES ffmpeg-7's libavcodec61 only enables
# the libopenh264 H.264 decoder. Omarchy 4.6's OWE live backgrounds (H.264 mp4
# intros/loops) need a working decoder, as on Tumbleweed with Packman's ffmpeg.
# Replace the dummy package with the upstream API-compatible build (soname 8).
%global debug_package %{nil}

Name:           libopenh264-8
Version:        2.6.0
Release:        1.omageeko%{?dist}
Summary:        H.264 codec library (OpenH264, real decoder)
License:        BSD-2-Clause
URL:            https://github.com/cisco/openh264
Source0:        %{url}/archive/refs/tags/v%{version}.tar.gz#/openh264-%{version}.tar.gz
BuildRequires:  gcc-c++ make nasm
Provides:       libopenh264.so.8()(64bit)

%description
OpenH264 is a codec library which supports H.264 encoding and decoding.
This is the upstream implementation replacing SLES's noopenh264 dummy library.

%prep
%autosetup -n openh264-%{version}

%build
make %{?_smp_mflags} BUILDTYPE=Release PREFIX=%{_prefix} LIBDIR_NAME=%{_lib} SHAREDLIB_DIR=%{_libdir}

%install
make install-shared DESTDIR=%{buildroot} PREFIX=%{_prefix} LIBDIR_NAME=%{_lib} SHAREDLIB_DIR=%{_libdir}
rm -rf %{buildroot}%{_includedir}/wels %{buildroot}%{_libdir}/pkgconfig

%files
%license LICENSE
%{_libdir}/libopenh264.so*
