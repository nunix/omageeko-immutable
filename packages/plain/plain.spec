# Port of omarchy-pkgs/pkgbuilds/plain (text editor for config files, 4.6).

Name:           plain
Version:        0.4.2
Release:        1.omageeko%{?dist}
Summary:        Omarchy's text editor for config files
License:        MIT
URL:            https://github.com/omacom/plain
Source0:        %{url}/archive/refs/tags/v%{version}.tar.gz#/%{name}-%{version}.tar.gz
BuildRequires:  cmake
BuildRequires:  gcc-c++
BuildRequires:  pkgconfig
BuildRequires:  cmake(Qt6Core)
BuildRequires:  cmake(Qt6Gui)
BuildRequires:  qt6-gui-private-devel
BuildRequires:  cmake(Qt6Test)
BuildRequires:  cmake(Qt6Qml)
BuildRequires:  cmake(Qt6Quick)
BuildRequires:  cmake(Qt6QuickControls2)
Requires:       hicolor-icon-theme
Requires:       libQt6Gui6
Requires:       libQt6Widgets6
Requires:       qt6-declarative-imports
Requires:       qt6-wayland
Requires:       xdg-desktop-portal

%description
Plain is Omarchy's text editor for config files: regular keys, theme colors,
and saves that never damage a file.

%prep
%autosetup -n %{name}-%{version}

%build
./bin/build

%install
install -Dm755 build/plain %{buildroot}%{_bindir}/plain
install -Dm644 LICENSE %{buildroot}%{_datadir}/licenses/%{name}/LICENSE
install -Dm644 pkgbuild/plain.svg %{buildroot}%{_datadir}/icons/hicolor/scalable/apps/plain.svg
install -Dm644 pkgbuild/plain.desktop %{buildroot}%{_datadir}/applications/plain.desktop

%files
%license LICENSE
%doc README.md
%{_bindir}/plain
%{_datadir}/applications/plain.desktop
%{_datadir}/icons/hicolor/scalable/apps/plain.svg
