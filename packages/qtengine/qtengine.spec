# Port of omarchy-pkgs/pkgbuilds/qtengine (Qt6 half only: the Qt5 split
# package upstream ships is skipped here; TW Qt5 theming goes through
# qt5ct/qt6ct configs and nothing in the 4.6 base needs the Qt5 engine).

Name:           qtengine
Version:        0.2.4
Release:        10.omageeko%{?dist}
Summary:        Easily configurable Qt6 platform theme using KDE color schemes
License:        BSD-2-Clause
URL:            https://github.com/kossLAN/qtengine
Source0:        %{url}/archive/%{version}/%{name}-%{version}.tar.gz
BuildRequires:  cmake
BuildRequires:  gcc-c++
BuildRequires:  pkgconfig
# omageeko-sles: SLES 16.1/Backports ship the KF6 ECM as kf6-extra-cmake-modules
# (the Tumbleweed name extra-cmake-modules does not exist here)
BuildRequires:  kf6-extra-cmake-modules
BuildRequires:  cmake(KF6ColorScheme)
BuildRequires:  cmake(KF6Config)
BuildRequires:  cmake(KF6IconThemes)
BuildRequires:  cmake(Qt6Core)
BuildRequires:  cmake(Qt6Gui)
BuildRequires:  qt6-gui-private-devel
BuildRequires:  cmake(Qt6Qml)
BuildRequires:  cmake(Qt6Quick)
BuildRequires:  cmake(Qt6QuickControls2)
Requires:       libQt6Gui6
Requires:       libQt6Widgets6
Requires:       libQt6Qml6
Requires:       qt6-declarative-imports

%description
Easily configurable Qt platform theme using KDE color schemes (Qt6 build).

%prep
%autosetup -n %{name}-%{version}

%build
# QtQuick Controls support (the theme.quickStyle option) is optional upstream
# and silently dropped when the module is missing; require it, as the PKGBUILD
# does. Every library lands in /usr/lib, so no install RPATH is needed.
cmake -B build-qt6 -S . \
  -D CMAKE_BUILD_TYPE=None \
  -D CMAKE_INSTALL_PREFIX=%{_prefix} \
  -D CMAKE_SKIP_INSTALL_RPATH=ON \
  -D CMAKE_REQUIRE_FIND_PACKAGE_Qt6QuickControls2=ON \
  -D BUILD_QT5=OFF \
  -D QT6_PLUGINDIR=%{_libdir}/qt6/plugins
cmake --build build-qt6

%install
DESTDIR=%{buildroot} cmake --install build-qt6
install -Dm644 LICENSE %{buildroot}%{_datadir}/licenses/%{name}/LICENSE

%files
%license LICENSE
%{_libdir}/qt6/plugins/platformthemes/libqt6engine-plugin.so
%{_libdir}/qt6/plugins/styles/libqt6engine-style.so
%{_libdir}/libqt6engine-common.so*
