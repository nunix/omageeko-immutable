# Port of omarchy-pkgs/pkgbuilds/flowtunes (local-model music player, 4.6).

Name:           flowtunes
Version:        0.4.1
Release:        1.omageeko%{?dist}
Summary:        Endless music in the genre you pick, made with Omarchy local music models
License:        MIT
URL:            https://github.com/omacom/flowtunes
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
Suggests:       omarchy-local-ai

%description
Flowtunes plays endless music in the genre you pick, made with Omarchy local
music models.

%prep
%autosetup -n %{name}-%{version}

%build
./bin/build

%install
DESTDIR=%{buildroot} cmake --install build --prefix /usr
install -Dm644 LICENSE %{buildroot}%{_datadir}/licenses/%{name}/LICENSE

%files
%license LICENSE
%{_bindir}/flowtunes
%{_datadir}/applications/flowtunes.desktop
%{_datadir}/icons/hicolor/scalable/apps/flowtunes.svg
