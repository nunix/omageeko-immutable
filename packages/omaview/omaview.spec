# Port of omarchy-pkgs/pkgbuilds/omaview (picture viewer/media player, 4.6).

Name:           omaview
Version:        0.1.2
Release:        1.omageeko%{?dist}
Summary:        Omarchy's picture viewer and media player
License:        MIT
URL:            https://github.com/omacom/omaview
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
BuildRequires:  pkgconfig(wayland-client)
BuildRequires:  wayland-protocols-devel
Requires:       ffmpeg
Requires:       hicolor-icon-theme
Requires:       libQt6Gui6
Requires:       libQt6Widgets6
Requires:       qt6-declarative-imports
Requires:       qt6-imageformats
Requires:       qt6-multimedia-imports
Requires:       libQt6Svg6
Requires:       qt6-wayland
Requires:       libwayland-client0
Requires:       wl-clipboard
Requires:       xdg-desktop-portal
Recommends:     wireplumber

%description
Omaview is Omarchy's picture viewer and media player in one window.

%prep
%autosetup -n %{name}-%{version}

%build
./bin/build

%install
install -Dm755 build/omaview %{buildroot}%{_bindir}/omaview
install -Dm644 LICENSE %{buildroot}%{_datadir}/licenses/%{name}/LICENSE
install -Dm644 share/omaview.svg %{buildroot}%{_datadir}/icons/hicolor/scalable/apps/omaview.svg
install -Dm644 share/omaview.desktop %{buildroot}%{_datadir}/applications/omaview.desktop

%files
%license LICENSE
%doc README.md
%{_bindir}/omaview
%{_datadir}/applications/omaview.desktop
%{_datadir}/icons/hicolor/scalable/apps/omaview.svg
