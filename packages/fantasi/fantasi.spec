# Port of omarchy-pkgs/pkgbuilds/fantasi (local image-model studio, 4.6).

Name:           fantasi
Version:        0.3.4
Release:        1.omageeko%{?dist}
Summary:        Make and change images with Omarchy local image models
License:        MIT
URL:            https://github.com/omacom/fantasi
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
BuildRequires:  cmake(Qt6Multimedia)
BuildRequires:  cmake(Qt6Svg)
BuildRequires:  cmake(Qt6ShaderTools)
Requires:       ffmpeg
Requires:       hicolor-icon-theme
Requires:       libQt6Gui6
Requires:       libQt6Widgets6
Requires:       qt6-declarative-imports
Requires:       qt6-multimedia-imports
Requires:       libQt6Svg6
Requires:       qt6-wayland
Requires:       xdg-desktop-portal
Suggests:       omarchy-local-ai

%description
Fantasi makes and changes images with Omarchy local image models.

%prep
%autosetup -n %{name}-%{version}

%build
./bin/build

%install
DESTDIR=%{buildroot} cmake --install build --prefix /usr
install -Dm644 LICENSE %{buildroot}%{_datadir}/licenses/%{name}/LICENSE

%files
%license LICENSE
%{_bindir}/fantasi
%{_datadir}/applications/fantasi.desktop
%{_datadir}/icons/hicolor/scalable/apps/fantasi.svg
