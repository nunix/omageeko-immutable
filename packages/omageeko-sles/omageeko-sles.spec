# omageeko-sles: the only system files the SLES Immutable target needs.
# Omarchy itself lives in ~/.local/share/omarchy (sles layer 03, option B); a
# display manager and PAM can only read system paths, so these two stay here.
# Built by sles/layers/03-omarchy in the SLES builder; installed transactionally.

Name:           omageeko-sles
Version:        1
Release:        3.omageeko%{?dist}
Summary:        System hooks for the userland Omarchy desktop on SLES Immutable
License:        MIT
URL:            https://github.com/omacom/omarchy
Source0:        omarchy.desktop
Source1:        omarchy-lock-password
# sddm/: upstream's SDDM theme + greeter config, vendored (see sddm/README)
BuildArch:      noarch
BuildRequires:  patch
BuildRequires:  systemd-rpm-macros
Requires:       uwsm
Requires:       hyprland
Requires:       quickshell
Requires:       pam

%description
The "Omarchy (Hyprland uwsm)" Wayland session for the display manager and the
PAM stack the Quickshell lock screen authenticates against
(/etc/pam.d/omarchy-lock-password, upstream's file with SUSE's common-account).
Everything else of Omarchy is installed per user under ~/.local/share/omarchy.

%package sddm
Summary:        Omarchy's SDDM login: Wayland greeter in Hyprland, Omarchy theme
Requires:       sddm-qt6
Requires:       hyprland
# Main.qml uses JetBrainsMono Nerd Font; the greeter (sddm user) can't see the userland copy
Requires:       jetbrains-mono-nerd-fonts

%description sddm
Upstream Omarchy's SDDM setup for SLES: /etc/sddm.conf.d/10-omarchy.conf (Wayland greeter
started by start-hyprland with /usr/share/sddm/hyprland.lua) and the "omarchy" theme.
Installed by sles/layers/03-omarchy when SDDM is the display manager.
Also fingerprint login next to the password (greeter-fingerprint/): a root service
listens for the finger while the greeter is up, and the PAM file that accepts its token
(/usr/share/omageeko-sles/pam.d/sddm-fingerprint). Layer 05 installs that file as
/etc/pam.d/sddm and enables the service on profiles with fprintd-pam.

%prep
# Main.qml stays upstream's in sddm/omarchy (verify.sh compares it); omageeko's changes are a patch
rm -rf theme && cp -a %{_sourcedir}/sddm/omarchy theme
patch -d theme -p1 --fuzz=0 --no-backup-if-mismatch -i %{_sourcedir}/sddm/Main.qml-fingerprint.patch

%build

%install
install -Dm644 %{SOURCE0} %{buildroot}%{_datadir}/wayland-sessions/omarchy.desktop
install -Dm644 %{SOURCE1} %{buildroot}%{_sysconfdir}/pam.d/omarchy-lock-password
install -Dm644 %{_sourcedir}/sddm/10-omarchy.conf %{buildroot}%{_sysconfdir}/sddm.conf.d/10-omarchy.conf
install -Dm644 %{_sourcedir}/sddm/hyprland.lua %{buildroot}%{_datadir}/sddm/hyprland.lua
install -d %{buildroot}%{_datadir}/sddm/themes/omarchy
install -m644 theme/* %{buildroot}%{_datadir}/sddm/themes/omarchy/
install -Dm755 %{_sourcedir}/greeter-fingerprint/greeter-fingerprint %{buildroot}%{_libexecdir}/omageeko-sles/greeter-fingerprint
install -Dm755 %{_sourcedir}/greeter-fingerprint/greeter-fingerprint-check %{buildroot}%{_libexecdir}/omageeko-sles/greeter-fingerprint-check
install -Dm644 %{_sourcedir}/greeter-fingerprint/omageeko-greeter-fingerprint.service %{buildroot}%{_unitdir}/omageeko-greeter-fingerprint.service
install -Dm644 %{_sourcedir}/greeter-fingerprint/pam-sddm-fingerprint %{buildroot}%{_datadir}/omageeko-sles/pam.d/sddm-fingerprint

%files
%{_datadir}/wayland-sessions/omarchy.desktop
%config(noreplace) %{_sysconfdir}/pam.d/omarchy-lock-password

%files sddm
%config(noreplace) %{_sysconfdir}/sddm.conf.d/10-omarchy.conf
%{_datadir}/sddm/hyprland.lua
%{_datadir}/sddm/themes/omarchy
%{_libexecdir}/omageeko-sles
%{_unitdir}/omageeko-greeter-fingerprint.service
%{_datadir}/omageeko-sles
