Name:       harbour-klangfaenger
Summary:    Music downloader for Spotify links (spotDL)
Version:    0.5.0
Release:    1
Group:      Qt/Qt
License:    MIT
URL:        https://github.com/TrulloF/harbour-klangfaenger

Requires:   sailfishsilica-qt5 >= 0.10.9
Requires:   nemo-qml-plugin-configuration-qt5
Requires:   sailfish-components-pickers-qt5
# spotDL runs in a Python virtual environment the app creates
Requires:   python3-base
# converts and tags audio
Requires:   ffmpeg-tools

BuildRequires:  pkgconfig(sailfishapp) >= 1.0.2
BuildRequires:  pkgconfig(Qt5Core)
BuildRequires:  pkgconfig(Qt5Qml)
BuildRequires:  pkgconfig(mlite5)
BuildRequires:  pkgconfig(Qt5Quick)
BuildRequires:  pkgconfig(Qt5Network)
BuildRequires:  desktop-file-utils

%description
Klangfaenger downloads the tracks of Spotify track, album and playlist links
with spotDL: Spotify only provides the metadata, the audio comes from
YouTube Music. Tracks spotDL cannot find are searched on YouTube with a
duration check.

%define src_root %{_sourcedir}/..

%prep
# Nothing to unpack - we build directly from the source tree

%build
%qmake5 %{src_root}/harbour-klangfaenger.pro
%make_build
lrelease %{src_root}/harbour-klangfaenger.pro

%install
rm -rf %{buildroot}
mkdir -p %{buildroot}%{_bindir}
install -m 755 harbour-klangfaenger %{buildroot}%{_bindir}/

mkdir -p %{buildroot}%{_datadir}/%{name}/backend
cp -r %{src_root}/qml %{buildroot}%{_datadir}/%{name}/
mkdir -p %{buildroot}%{_datadir}/%{name}/translations
install -m 644 -p %{src_root}/translations/%{name}-*.qm %{buildroot}%{_datadir}/%{name}/translations/
install -m 644 -p %{src_root}/backend/klangfaenger.py %{buildroot}%{_datadir}/%{name}/backend/

mkdir -p %{buildroot}%{_datadir}/applications
install -m 644 -p %{src_root}/%{name}.desktop %{buildroot}%{_datadir}/applications/
desktop-file-install --delete-original       \
  --dir %{buildroot}%{_datadir}/applications  \
   %{buildroot}%{_datadir}/applications/*.desktop

# D-Bus activation for the share target: sailjail generates this file only
# for sandboxed apps
mkdir -p %{buildroot}%{_datadir}/dbus-1/services
install -m 644 -p %{src_root}/io.github.trullof.harbour-klangfaenger.service \
    %{buildroot}%{_datadir}/dbus-1/services/

for size in 86x86 108x108 128x128 172x172; do
    mkdir -p %{buildroot}%{_datadir}/icons/hicolor/${size}/apps
    install -m 644 -p %{src_root}/icons/${size}/%{name}.png \
        %{buildroot}%{_datadir}/icons/hicolor/${size}/apps/
done

%files
%defattr(-,root,root,-)
%{_bindir}/%{name}
%{_datadir}/%{name}
%{_datadir}/applications/%{name}.desktop
%{_datadir}/dbus-1/services/io.github.trullof.harbour-klangfaenger.service
%{_datadir}/icons/hicolor/*/apps/%{name}.png
