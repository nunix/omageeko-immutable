# Port of omarchy-pkgs/pkgbuilds/omarchy-screensaver (native Wayland
# screensaver binary, 4.6 lock/idle flow launches /usr/lib/omarchy-screensaver/).

Name:           omarchy-screensaver
Version:        1.3.1
Release:        1.omageeko%{?dist}
Summary:        Native Wayland screensaver for Omarchy
License:        MIT
URL:            https://github.com/omacom/omarchy-screensaver
Source0:        %{url}/archive/refs/tags/v%{version}.tar.gz#/%{name}-%{version}.tar.gz
BuildRequires:  cargo
BuildRequires:  pkgconfig
BuildRequires:  pkgconfig(xkbcommon)
BuildRequires:  pkgconfig(fontconfig)
Requires:       libxkbcommon0
Requires:       libfontconfig1

%description
Native Wayland screensaver for Omarchy, launched by the lock/idle flow.

%prep
%autosetup -n %{name}-%{version}
cargo fetch --locked --target %{_target_cpu}-unknown-linux-gnu

%build
export CARGO_TARGET_DIR=target
cargo build --frozen --release

%install
# omageeko-sles: upstream execs /usr/lib/omarchy-screensaver/omarchy-screensaver;
# %{_libdir} is /usr/lib64 on x86_64, so pin the /usr/lib path explicitly.
install -Dm755 target/release/omarchy-launch-screensaver %{buildroot}%{_prefix}/lib/%{name}/omarchy-screensaver
install -Dm644 LICENSE %{buildroot}%{_datadir}/licenses/%{name}/LICENSE
install -Dm644 README.md %{buildroot}%{_datadir}/doc/%{name}/README.md

%files
%license LICENSE
%{_datadir}/doc/%{name}/
%{_prefix}/lib/%{name}/omarchy-screensaver
