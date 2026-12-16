# Port of omarchy-pkgs/pkgbuilds/omarchy-local-ai (local-model engine, 4.6).
# The engine is Python and drives models through systemd user units (Quadlet);
# podman/crun are installed by omarchy agent local use when a model is set up.

Name:           omarchy-local-ai
Version:        0.22.0
Release:        1.omageeko%{?dist}
Summary:        Run open models locally for Omarchy's coding agents, with curated recipes per machine
License:        MIT
URL:            https://github.com/omacom/omarchy-local-ai
Source0:        %{url}/archive/refs/tags/v%{version}.tar.gz#/%{name}-%{version}.tar.gz
BuildArch:      noarch
Requires:       python3
Requires:       systemd
Recommends:     podman
Suggests:       crun

%description
Run open models locally for Omarchy's coding agents, with curated recipes per
machine. The recipe catalog and the engine ship as one tree so they always
match; omarchy-agent-local runs it through the command on PATH.

%prep
%autosetup -n %{name}-%{version}

%build
# No build step: Python engine plus catalog data.

%install
install -dm755 %{buildroot}%{_datadir}/%{name}
cp -a catalog.toml best.toml recipes runtimes reviews measurements %{buildroot}%{_datadir}/%{name}/
install -Dm644 agent_local.py %{buildroot}%{_datadir}/%{name}/agent_local.py
install -Dm755 omarchy-local-ai %{buildroot}%{_datadir}/%{name}/omarchy-local-ai
install -dm755 %{buildroot}%{_bindir}
ln -s %{_datadir}/%{name}/omarchy-local-ai %{buildroot}%{_bindir}/%{name}
install -Dm644 README.md %{buildroot}%{_datadir}/doc/%{name}/README.md
install -Dm644 docs/engine.md %{buildroot}%{_datadir}/doc/%{name}/engine.md
install -Dm644 LICENSE %{buildroot}%{_datadir}/licenses/%{name}/LICENSE

%files
%license LICENSE
%{_datadir}/doc/%{name}/
%{_bindir}/omarchy-local-ai
%{_datadir}/omarchy-local-ai/
