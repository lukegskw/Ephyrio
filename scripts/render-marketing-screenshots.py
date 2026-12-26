#!/usr/bin/env python3
"""Render App Store marketing screenshots in Ephyrio's organic 'Fundo do Mar' jellyfish theme.

Uses Headless Chrome + ImageMagick to render 153 opaque 8-bit sRGB PNGs sized for Apple's
App Store Connect slots (iPhone 1206x2622, iPad 2064x2752, Mac 1280x800, Apple TV 1920x1080)
across all 9 store locales, using real native app captures and matching vector demo covers.
"""
import argparse
import base64
import html
import os
import shutil
import struct
import subprocess
import tempfile
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
_default_captures = ROOT / "docs/design/store/captures"
CAPTURES = Path(os.environ["EPHYRIO_CAPTURES_DIR"]) if os.environ.get("EPHYRIO_CAPTURES_DIR") else (
    _default_captures if _default_captures.exists() else ROOT / "build/store-captures-backup"
)
COVERS = ROOT / "docs/release/media/covers"
LOGO = ROOT / "docs/design/logo/ephyrio-mark.svg"
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"

# Map store-only locales to the closest captured app UI locale.
CAPTURE_LOCALE = {
    "en-US": "en-US",
    "en-GB": "en-US",
    "es-MX": "es-ES",
    "pt-BR": "pt-BR",
    "es-ES": "es-ES",
    "de-DE": "de-DE",
    "fr-FR": "fr-FR",
    "it": "it",
    "no": "en-US",
}

# Each slide: (eyebrow, headline_cream_line, headline_mint_line, subtitle)
SLIDES = {
    "en-US": {
        "iPhone": [
            ('Ephyrio for Jellyfin', 'Your music,', 'from your server.', 'Direct FLAC & ALAC, synced lyrics, ReplayGain and Sleep Timer — free.'),
            ('10-Band EQ & Crossfade', 'Shape your sound', 'in real time.', '10-band equalizer with presets, preamp, peak limiter & smooth crossfade.'),
            ('Offline listening', 'Your music,', 'even offline.', 'Download tracks, albums, artists & playlists with custom transcoding quality.'),
            ('CarPlay & Siri', 'Built for', 'CarPlay & Siri.', 'A–Z library browsing, playlists, Shortcuts & hands-free voice control.'),
            ('Universal Apple App', 'iPhone, iPad,', 'Mac & Apple TV.', 'One native app with Home widgets, Apple Watch, Chromecast & remote handoff.'),
            ('Queue & Instant Search', 'Instant search.', 'Live queue.', 'Drag to reorder, edit playlists, cast via AirPlay & sync with Jellyfin.'),
        ],
        "iPad": [
            ('Ephyrio for Jellyfin', 'Your Jellyfin library,', 'native on iPad.', 'Fast browsing with direct FLAC & ALAC, synced lyrics and ReplayGain.'),
            ('Now Playing', 'Artwork-first', 'listening focus.', 'Synced lyrics, Chromecast & AirPlay, Sleep Timer and editable live queue.'),
            ('10-Band EQ & Crossfade', 'Tune every band', 'in real time.', '10-band equalizer with presets, preamp, peak limiter and smooth crossfade.'),
            ('Offline listening', 'Take your albums', 'anywhere offline.', 'Download songs, albums, artists & playlists with selectable audio quality.'),
            ('Instant Search', 'Find any track', 'in seconds.', 'Search songs, albums, artists and playlists across your entire server.'),
            ('Live Queue', 'Shape your queue', 'your way.', 'Reorder, edit playlists, switch accounts and sync favorites with Jellyfin.'),
        ],
        "Mac": [
            ('Native macOS', 'Native Jellyfin ', 'player for Mac.', 'Direct FLAC playback, offline Downloads, synced lyrics and ReplayGain.'),
            ('10-Band EQ & Crossfade', 'Real-time 10-band ', 'equalizer & crossfade.', 'Live frequency faders, curated presets, preamp and smooth track blending.'),
            ('Full Library', 'Browse every ', 'album and artist.', 'Sortable track table, full playlist editing, multi-account and filters.'),
            ('Instant Search', 'Search your ', 'entire server.', 'Keyboard shortcuts, Sleep Timer, media keys and iPhone remote handoff.'),
            ('Drag & Drop Queue', 'Edit your ', 'queue live.', 'Expandable queue and synced lyrics inspector synced with your library.'),
        ],
        "TV": [
            ('Native Apple TV', 'Your Jellyfin music ', 'on Apple TV.', 'Living Room Ambient mode, synced lyrics, Sleep Timer and Siri Remote.'),
            ('10-Band EQ & Crossfade', '10-band equalizer ', 'on your Apple TV.', 'Curated presets, preamp, crossfade and 2×–4× fast-forward on the timeline.'),
            ('Big-Screen Home', 'Shelves made for ', 'the living room.', 'Recently played, latest albums, favorites, multi-account and mixes.'),
            ('Now Playing', 'Crisp artwork ', 'and timeline seek.', 'Queue control, ReplayGain and instant playback handoff from iPhone.'),
        ],
        "Watch": [
            ('Apple Watch', 'Control from', 'your wrist.', ''),
            ('Up Next Queue', 'Jump to', 'any track.', ''),
            ('Quick Browse', 'Favorites &', 'playlists.', ''),
        ],
    },
    "en-GB": {
        "iPhone": [
            ('Ephyrio for Jellyfin', 'Your music,', 'from your server.', 'Direct FLAC & ALAC, synced lyrics, ReplayGain and Sleep Timer — free.'),
            ('10-Band EQ & Crossfade', 'Shape your sound', 'in real time.', '10-band equaliser with presets, preamp, peak limiter & smooth crossfade.'),
            ('Offline listening', 'Your music,', 'even offline.', 'Download tracks, albums, artists & playlists with custom transcoding quality.'),
            ('CarPlay & Siri', 'Built for', 'CarPlay & Siri.', 'A–Z library browsing, playlists, Shortcuts & hands-free voice control.'),
            ('Universal Apple App', 'iPhone, iPad,', 'Mac & Apple TV.', 'One native app with Home widgets, Apple Watch, Chromecast & remote handoff.'),
            ('Queue & Instant Search', 'Instant search.', 'Live queue.', 'Drag to reorder, edit playlists, cast via AirPlay & sync with Jellyfin.'),
        ],
        "iPad": [
            ('Ephyrio for Jellyfin', 'Your Jellyfin library,', 'native on iPad.', 'Fast browsing with direct FLAC & ALAC, synced lyrics and ReplayGain.'),
            ('Now Playing', 'Artwork-first', 'listening focus.', 'Synced lyrics, Chromecast & AirPlay, Sleep Timer and editable live queue.'),
            ('10-Band EQ & Crossfade', 'Tune every band', 'in real time.', '10-band equaliser with presets, preamp, peak limiter and smooth crossfade.'),
            ('Offline listening', 'Take your albums', 'anywhere offline.', 'Download songs, albums, artists & playlists with selectable audio quality.'),
            ('Instant Search', 'Find any track', 'in seconds.', 'Search songs, albums, artists and playlists across your entire server.'),
            ('Live Queue', 'Shape your queue', 'your way.', 'Reorder, edit playlists, switch accounts and sync favourites with Jellyfin.'),
        ],
        "Mac": [
            ('Native macOS', 'Native Jellyfin ', 'player for Mac.', 'Direct FLAC playback, offline Downloads, synced lyrics and ReplayGain.'),
            ('10-Band EQ & Crossfade', 'Real-time 10-band ', 'equaliser & crossfade.', 'Live frequency faders, curated presets, preamp and smooth track blending.'),
            ('Full Library', 'Browse every ', 'album and artist.', 'Sortable track table, full playlist editing, multi-account and filters.'),
            ('Instant Search', 'Search your ', 'entire server.', 'Keyboard shortcuts, Sleep Timer, media keys and iPhone remote handoff.'),
            ('Drag & Drop Queue', 'Edit your ', 'queue live.', 'Expandable queue and synced lyrics inspector synced with your library.'),
        ],
        "TV": [
            ('Native Apple TV', 'Your Jellyfin music ', 'on Apple TV.', 'Living Room Ambient mode, synced lyrics, Sleep Timer and Siri Remote.'),
            ('10-Band EQ & Crossfade', '10-band equaliser ', 'on your Apple TV.', 'Curated presets, preamp, crossfade and 2×–4× fast-forward on the timeline.'),
            ('Big-Screen Home', 'Shelves made for ', 'the living room.', 'Recently played, latest albums, favourites, multi-account and mixes.'),
            ('Now Playing', 'Crisp artwork ', 'and timeline seek.', 'Queue control, ReplayGain and instant playback handoff from iPhone.'),
        ],
        "Watch": [
            ('Apple Watch', 'Control from', 'your wrist.', ''),
            ('Up Next Queue', 'Jump to', 'any track.', ''),
            ('Quick Browse', 'Favourites &', 'playlists.', ''),
        ],
    },
    "pt-BR": {
        "iPhone": [
            ('Ephyrio para Jellyfin', 'Sua música,', 'do seu servidor.', 'FLAC direto, letras sincronizadas, ReplayGain e timer de sono — grátis.'),
            ('EQ de 10 Bandas e Crossfade', 'Ajuste seu som', 'em tempo real.', 'Equalizador de 10 bandas com presets, pré-amp e crossfade entre faixas.'),
            ('Ouça sem internet', 'Suas músicas,', 'mesmo offline.', 'Baixe faixas, álbuns, artistas e playlists com qualidade de transcodificação.'),
            ('CarPlay e Siri', 'Feito para', 'CarPlay e Siri.', 'Índice A–Z, playlists, Atalhos e comandos de voz no carro sem distrações.'),
            ('App Universal Apple', 'iPhone, iPad,', 'Mac e Apple TV.', 'Um app nativo com widgets, Apple Watch, Chromecast e controle remoto.'),
            ('Busca e Fila ao Vivo', 'Busca instantânea.', 'Fila ao vivo.', 'Reordene fila e playlists, envie por AirPlay e sincronize com o Jellyfin.'),
        ],
        "iPad": [
            ('Ephyrio para Jellyfin', 'Sua biblioteca,', 'nativa no iPad.', 'Navegação rápida com FLAC direto, letras sincronizadas e ReplayGain.'),
            ('Reproduzindo', 'Foco total na', 'capa e no som.', 'Letras sincronizadas, Chromecast e AirPlay, timer de sono e fila ao vivo.'),
            ('EQ de 10 Bandas e Crossfade', 'Equalize cada', 'faixa ao vivo.', 'Equalizador de 10 bandas com presets, pré-amplificador e crossfade suave.'),
            ('Ouça sem internet', 'Leve seus álbuns', 'para qualquer lugar.', 'Baixe músicas, álbuns, artistas e playlists com escolha de qualidade.'),
            ('Busca Instantânea', 'Encontre qualquer', 'faixa na hora.', 'Pesquise músicas, álbuns, artistas e playlists em todo o seu servidor.'),
            ('Fila ao Vivo', 'Organize sua fila', 'do seu jeito.', 'Edite playlists, alterne contas e sincronize favoritos com o Jellyfin.'),
        ],
        "Mac": [
            ('macOS Nativo', 'Player nativo ', 'para o seu Mac.', 'FLAC direto, Downloads offline com transcodificação, letras e ReplayGain.'),
            ('EQ de 10 Bandas e Crossfade', 'Equalizador de 10 ', 'bandas e crossfade.', 'Ajuste frequências ao vivo com presets, pré-amp e transição suave.'),
            ('Biblioteca Completa', 'Explore todos os ', 'álbuns e artistas.', 'Tabela ordenável, edição completa de playlists, contas e filtros.'),
            ('Busca Instantânea', 'Busque em todo ', 'o seu servidor.', 'Atalhos de teclado, timer de sono, teclas de mídia e handoff do iPhone.'),
            ('Fila com Arraste', 'Edite sua fila ', 'ao vivo.', 'Painel expansível de fila e letras sincronizadas com seu servidor.'),
        ],
        "TV": [
            ('Apple TV Nativo', 'Suas músicas ', 'na Apple TV.', 'Modo Ambiente em tela cheia, letras sincronizadas, timer e Siri Remote.'),
            ('EQ de 10 Bandas e Crossfade', 'Equalizador de 10 ', 'bandas na Apple TV.', 'Presets prontos, pré-amp, crossfade e avanço 2×–4× na linha do tempo.'),
            ('Sala de Estar', 'Estantes feitas ', 'para a sua TV.', 'Ouvidas recentemente, álbuns, favoritos, múltiplas contas e mixes.'),
            ('Reproduzindo', 'Capas nítidas e ', 'linha do tempo.', 'Controle de fila, ReplayGain e transferência instantânea do iPhone.'),
        ],
        "Watch": [
            ('Apple Watch', 'Controle no', 'seu pulso.', ''),
            ('Fila ao Vivo', 'Escolha a', 'próxima faixa.', ''),
            ('Acesso Rápido', 'Favoritos e', 'playlists.', ''),
        ],
    },
    "es-ES": {
        "iPhone": [
            ('Ephyrio para Jellyfin', 'Tu música,', 'desde tu servidor.', 'FLAC directo, letras sincronizadas, ReplayGain y temporizador — gratis.'),
            ('EQ de 10 Bandas y Crossfade', 'Ajusta tu sonido', 'en tiempo real.', 'Ecualizador de 10 bandas con preajustes, preampli y crossfade suave.'),
            ('Sin conexión', 'Tu música,', 'incluso offline.', 'Descarga canciones, álbumes, artistas y listas con calidad configurable.'),
            ('CarPlay y Siri', 'Hecho para', 'CarPlay y Siri.', 'Índice A–Z, listas, Atajos y control por voz en el coche sin soltar el volante.'),
            ('App Universal Apple', 'iPhone, iPad,', 'Mac y Apple TV.', 'Una app nativa con widgets, Apple Watch, Chromecast y control remoto.'),
            ('Cola y Búsqueda', 'Búsqueda rápida.', 'Cola en vivo.', 'Edita listas y cola, usa AirPlay y sincroniza favoritos con Jellyfin.'),
        ],
        "iPad": [
            ('Ephyrio para Jellyfin', 'Tu biblioteca,', 'nativa en iPad.', 'Navegación fluida con FLAC directo, letras sincronizadas y ReplayGain.'),
            ('Reproduciendo', 'Protagonismo para', 'cada carátula.', 'Letras sincronizadas, Chromecast y AirPlay, temporizador y cola editable.'),
            ('EQ de 10 Bandas y Crossfade', 'Ajusta cada banda', 'en tiempo real.', 'Ecualizador de 10 bandas con preajustes, preamplificador y crossfade.'),
            ('Sin conexión', 'Lleva tu música', 'a cualquier parte.', 'Descarga temas, álbumes, artistas y listas con calidad seleccionable.'),
            ('Búsqueda Rápida', 'Encuentra cualquier', 'tema al instante.', 'Busca canciones, álbumes, artistas y listas en todo tu servidor.'),
            ('Cola en Vivo', 'Organiza tu cola', 'a tu manera.', 'Edita listas, cambia de cuenta y sincroniza favoritos con Jellyfin.'),
        ],
        "Mac": [
            ('macOS Nativo', 'Reproductor nativo ', 'para tu Mac.', 'FLAC directo, Descargas offline con calidad, letras y ReplayGain.'),
            ('EQ de 10 Bandas y Crossfade', 'Ecualizador de 10 ', 'bandas y crossfade.', 'Faders en vivo, preajustes, preamplificador y transición suave.'),
            ('Biblioteca Completa', 'Explora todos tus ', 'álbumes y artistas.', 'Tabla ordenable, edición completa de listas, cuentas y filtros.'),
            ('Búsqueda Instantánea', 'Busca en todo ', 'tu servidor.', 'Atajos de teclado, temporizador, teclas multimedia y envío desde iPhone.'),
            ('Cola con Arrastre', 'Edita tu cola ', 'en directo.', 'Inspector de cola y letras sincronizadas con tu biblioteca.'),
        ],
        "TV": [
            ('Apple TV Nativo', 'Tu música Jellyfin ', 'en Apple TV.', 'Modo Ambiente, letras sincronizadas, temporizador y Siri Remote.'),
            ('EQ de 10 Bandas y Crossfade', 'Ecualizador de 10 ', 'bandas en Apple TV.', 'Preajustes, preamplificador, crossfade y avance 2×–4× en la línea de tiempo.'),
            ('Pantalla Grande', 'Estanterías para ', 'tu salón.', 'Recientes, últimos álbumes, favoritos, varias cuentas y mezclas.'),
            ('Reproduciendo', 'Carátulas nítidas y ', 'línea de tiempo.', 'Gestión de cola, ReplayGain y envío instantáneo desde tu iPhone.'),
        ],
        "Watch": [
            ('Apple Watch', 'Control en', 'tu muñeca.', ''),
            ('Cola en Vivo', 'Salta a', 'cualquier tema.', ''),
            ('Acceso Rápido', 'Favoritos y', 'listas.', ''),
        ],
    },
    "es-MX": {
        "iPhone": [
            ('Ephyrio para Jellyfin', 'Tu música,', 'desde tu servidor.', 'FLAC directo, letras sincronizadas, ReplayGain y temporizador — gratis.'),
            ('EQ de 10 Bandas y Crossfade', 'Ajusta tu sonido', 'en tiempo real.', 'Ecualizador de 10 bandas con preajustes, preampli y crossfade suave.'),
            ('Sin conexión', 'Tu música,', 'incluso offline.', 'Descarga canciones, álbumes, artistas y playlists con calidad configurable.'),
            ('CarPlay y Siri', 'Hecho para', 'CarPlay y Siri.', 'Índice A–Z, playlists, Atajos y control por voz en el auto sin distracciones.'),
            ('App Universal Apple', 'iPhone, iPad,', 'Mac y Apple TV.', 'Una app nativa con widgets, Apple Watch, Chromecast y control remoto.'),
            ('Cola y Búsqueda', 'Búsqueda rápida.', 'Cola en vivo.', 'Edita playlists y cola, usa AirPlay y sincroniza favoritos con Jellyfin.'),
        ],
        "iPad": [
            ('Ephyrio para Jellyfin', 'Tu biblioteca,', 'nativa en iPad.', 'Navegación rápida con FLAC directo, letras sincronizadas y ReplayGain.'),
            ('Reproduciendo', 'Protagonismo para', 'cada portada.', 'Letras sincronizadas, Chromecast y AirPlay, temporizador y cola editable.'),
            ('EQ de 10 Bandas y Crossfade', 'Ajusta cada banda', 'en tiempo real.', 'Ecualizador de 10 bandas con preajustes, preamplificador y crossfade.'),
            ('Sin conexión', 'Lleva tu música', 'a donde vayas.', 'Descarga canciones, álbumes, artistas y playlists con calidad elegible.'),
            ('Búsqueda Rápida', 'Encuentra cualquier', 'canción al instante.', 'Busca canciones, álbumes, artistas y playlists en todo tu servidor.'),
            ('Cola en Vivo', 'Organiza tu cola', 'como tú quieras.', 'Edita playlists, alterna cuentas y sincroniza favoritos con Jellyfin.'),
        ],
        "Mac": [
            ('macOS Nativo', 'Reproductor nativo ', 'para tu Mac.', 'FLAC directo, Descargas offline con calidad, letras y ReplayGain.'),
            ('EQ de 10 Bandas y Crossfade', 'Ecualizador de 10 ', 'bandas y crossfade.', 'Controles en vivo, preajustes, preamplificador y transición suave.'),
            ('Biblioteca Completa', 'Explora todos tus ', 'álbumes y artistas.', 'Tabla ordenable, edición completa de playlists, cuentas y filtros.'),
            ('Búsqueda Instantánea', 'Busca en todo ', 'tu servidor.', 'Atajos de teclado, temporizador, teclas multimedia y envío desde iPhone.'),
            ('Cola con Arrastre', 'Edita tu cola ', 'en vivo.', 'Panel de cola y letras sincronizadas con tu servidor Jellyfin.'),
        ],
        "TV": [
            ('Apple TV Nativo', 'Tu música Jellyfin ', 'en Apple TV.', 'Modo Ambiente, letras sincronizadas, temporizador y Siri Remote.'),
            ('EQ de 10 Bandas y Crossfade', 'Ecualizador de 10 ', 'bandas en Apple TV.', 'Preajustes, preamplificador, crossfade y avance 2×–4× en la línea de tiempo.'),
            ('Pantalla Grande', 'Estanterías para ', 'tu sala.', 'Recientes, nuevos álbumes, favoritos, varias cuentas y mezclas.'),
            ('Reproduciendo', 'Portadas nítidas y ', 'línea de tiempo.', 'Control de cola, ReplayGain y envío instantáneo desde tu iPhone.'),
        ],
        "Watch": [
            ('Apple Watch', 'Control en', 'tu muñeca.', ''),
            ('Cola en Vivo', 'Elige la', 'siguiente.', ''),
            ('Acceso Rápido', 'Favoritos y', 'playlists.', ''),
        ],
    },
    "de-DE": {
        "iPhone": [
            ('Ephyrio für Jellyfin', 'Deine Musik,', 'von deinem Server.', 'FLAC-Direct-Play, Songtexte, ReplayGain und Sleep-Timer — kostenlos.'),
            ('10-Band-EQ & Crossfade', 'Forme deinen', 'Sound live.', '10-Band-Equalizer mit Presets, Vorverstärker und sanftem Crossfade.'),
            ('Offline hören', 'Deine Musik,', 'auch offline.', 'Lade Songs, Alben, Interpreten & Playlists in wählbarer Qualität herunter.'),
            ('CarPlay & Siri', 'Gemacht für', 'CarPlay & Siri.', 'A–Z-Bibliothek, Playlists, Kurzbefehle und Sprachsteuerung im Auto.'),
            ('Universal-App', 'iPhone, iPad,', 'Mac & Apple TV.', 'Eine native App mit Widgets, Apple Watch, Chromecast & Fernsteuerung.'),
            ('Suche & Warteschlange', 'Sofortsuche.', 'Live-Warteschlange.', 'Playlists bearbeiten, AirPlay nutzen und Favoriten mit Jellyfin abgleichen.'),
        ],
        "iPad": [
            ('Ephyrio für Jellyfin', 'Deine Bibliothek,', 'nativ auf dem iPad.', 'Schnelles Stöbern mit direktem FLAC, Liedtexten und ReplayGain.'),
            ('Wiedergabe', 'Albumcover im', 'Mittelpunkt.', 'Liedtexte, Chromecast & AirPlay, Sleep-Timer und Live-Warteschlange.'),
            ('10-Band-EQ & Crossfade', 'Jedes Band live', 'fein abstimmen.', '10-Band-Equalizer mit Presets, Vorverstärker und sanftem Crossfade.'),
            ('Offline hören', 'Nimm deine Alben', 'einfach offline mit.', 'Lade Songs, Alben, Interpreten und Playlists in deiner Wunschqualität.'),
            ('Sofortsuche', 'Jeden Titel in', 'Sekunden finden.', 'Durchsuche Songs, Alben, Interpreten und Playlists auf deinem Server.'),
            ('Live-Warteschlange', 'Deine Warteschlange', 'genau nach Plan.', 'Playlists bearbeiten, Konten wechseln und Favoriten synchronisieren.'),
        ],
        "Mac": [
            ('Natives macOS', 'Nativer Player ', 'für deinen Mac.', 'FLAC-Direct-Play, Offline-Downloads mit Qualität, Songtexte & ReplayGain.'),
            ('10-Band-EQ & Crossfade', 'Echtzeit-10-Band- ', 'EQ & Crossfade.', 'Live-Regler, Presets, Vorverstärker und fließende Titelübergänge.'),
            ('Volle Mediathek', 'Alle Alben und ', 'Interpreten.', 'Sortierbare Tabelle, volle Playlist-Bearbeitung, Konten und Filter.'),
            ('Sofortsuche', 'Durchsuche deinen ', 'ganzen Server.', 'Tastenkürzel, Sleep-Timer, Medientasten und Übergabe vom iPhone.'),
            ('Drag & Drop', 'Warteschlange ', 'live bearbeiten.', 'Warteschlangen- und Liedtext-Inspektor synchron zu deinem Server.'),
        ],
        "TV": [
            ('Natives Apple TV', 'Deine Jellyfin-Musik ', 'auf Apple TV.', 'Ambient-Modus, synchronisierte Liedtexte, Sleep-Timer & Siri Remote.'),
            ('10-Band-EQ & Crossfade', '10-Band-Equalizer ', 'auf Apple TV.', 'Presets, Vorverstärker, Crossfade und 2×–4× Spulen auf der Zeitleiste.'),
            ('Großer Bildschirm', 'Regale fürs ', 'Wohnzimmer.', 'Zuletzt gehört, neue Alben, Favoriten, mehrere Konten und Mixes.'),
            ('Wiedergabe', 'Scharfe Cover und ', 'Zeitleiste.', 'Warteschlange, ReplayGain und direkte Übergabe vom iPhone.'),
        ],
        "Watch": [
            ('Apple Watch', 'Steuerung am', 'Handgelenk.', ''),
            ('Warteschlange', 'Direkt zum', 'nächsten Song.', ''),
            ('Schnellzugriff', 'Favoriten &', 'Playlists.', ''),
        ],
    },
    "fr-FR": {
        "iPhone": [
            ('Ephyrio pour Jellyfin', 'Votre musique,', 'depuis votre serveur.', 'FLAC direct, paroles synchronisées, ReplayGain et minuteur — gratuit.'),
            ('Égaliseur 10 Bandes & Crossfade', 'Sculptez le son', 'en temps réel.', 'Égaliseur 10 bandes avec préréglages, préampli et fondu enchaîné.'),
            ('Écoute hors ligne', 'Votre musique,', 'même hors ligne.', 'Téléchargez titres, albums, artistes et playlists à la qualité voulue.'),
            ('CarPlay et Siri', 'Pensé pour', 'CarPlay et Siri.', 'Index A–Z, playlists, Raccourcis et commande vocale mains libres.'),
            ('App Universelle', 'iPhone, iPad,', 'Mac et Apple TV.', 'Une app native avec widgets, Apple Watch, Chromecast et télécommande.'),
            ('File et Recherche', 'Recherche rapide.', 'File en direct.', 'Éditez playlists et file, diffusez en AirPlay et synchronisez Jellyfin.'),
        ],
        "iPad": [
            ('Ephyrio pour Jellyfin', 'Votre bibliothèque,', 'native sur iPad.', 'Navigation fluide avec FLAC direct, paroles synchronisées et ReplayGain.'),
            ('Lecture en cours', 'Vos pochettes au', 'premier plan.', 'Paroles synchronisées, Chromecast, AirPlay, minuteur et file en direct.'),
            ('Égaliseur 10 Bandes & Crossfade', 'Réglez chaque', 'bande en direct.', 'Égaliseur 10 bandes avec préréglages, préampli et fondu enchaîné.'),
            ('Hors ligne', 'Emportez vos albums', 'partout avec vous.', 'Téléchargez titres, albums, artistes et playlists avec qualité au choix.'),
            ('Recherche Rapide', 'Trouvez chaque titre', 'en un instant.', 'Explorez morceaux, albums, artistes et playlists sur tout le serveur.'),
            ('File en Direct', 'Composez votre file', 'selon vos envies.', 'Éditez vos playlists, changez de compte et synchronisez vos favoris.'),
        ],
        "Mac": [
            ('macOS Natif', 'Lecteur natif ', 'pour votre Mac.', 'FLAC direct, Téléchargements hors ligne, paroles et ReplayGain.'),
            ('Égaliseur 10 Bandes & Crossfade', 'Égaliseur 10 bandes ', 'et crossfade.', 'Curseurs en direct, préréglages, préampli et transitions fluides.'),
            ('Bibliothèque Complète', 'Parcourez tous vos ', 'albums et artistes.', 'Tableau triable, édition complète des playlists, comptes et filtres.'),
            ('Recherche Instantanée', 'Cherchez sur tout ', 'votre serveur.', 'Raccourcis clavier, minuteur, touches multimédias et relais iPhone.'),
            ('Glisser-Déposer', 'Modifiez votre file ', 'en direct.', 'Inspecteur de file et paroles synchronisées avec votre serveur.'),
        ],
        "TV": [
            ('Apple TV Natif', 'Votre musique ', 'sur Apple TV.', 'Mode Ambiant, paroles synchronisées, minuteur et Siri Remote.'),
            ('Égaliseur 10 Bandes & Crossfade', 'Égaliseur 10 bandes ', 'sur Apple TV.', 'Préréglages, préampli, crossfade et avance rapide 2×–4× sur la timeline.'),
            ('Grand Écran', 'Pensé pour ', 'votre salon.', 'Écoutes récentes, albums, favoris, multi-comptes et mix instantanés.'),
            ('Lecture en Cours', 'Pochettes nettes et ', 'ligne de temps.', 'Gestion de file, ReplayGain et transfert instantané depuis l’iPhone.'),
        ],
        "Watch": [
            ('Apple Watch', 'Contrôle au', 'poignet.', ''),
            ('File d’attente', 'Passez à', 'chaque titre.', ''),
            ('Accès Rapide', 'Favoris et', 'playlists.', ''),
        ],
    },
    "it": {
        "iPhone": [
            ('Ephyrio per Jellyfin', 'La tua musica,', 'dal tuo server.', 'FLAC diretto, testi sincronizzati, ReplayGain e timer — gratis.'),
            ('EQ 10 Bande e Crossfade', 'Modella il suono', 'in tempo reale.', 'Equalizzatore a 10 bande con preset, preamplificatore e crossfade.'),
            ('Ascolto offline', 'La tua musica,', 'anche offline.', 'Scarica brani, album, artisti e playlist con qualità configurabile.'),
            ('CarPlay e Siri', 'Creato per', 'CarPlay e Siri.', 'Indice A–Z, playlist, Comandi Rapidi e controllo vocale in auto.'),
            ('App Universale', 'iPhone, iPad,', 'Mac e Apple TV.', 'Un’app nativa con widget, Apple Watch, Chromecast e controllo remoto.'),
            ('Coda e Ricerca', 'Ricerca istantanea.', 'Coda dal vivo.', 'Modifica playlist e coda, usa AirPlay e sincronizza con Jellyfin.'),
        ],
        "iPad": [
            ('Ephyrio per Jellyfin', 'La tua libreria,', 'nativa su iPad.', 'Sfoglia album e playlist con FLAC diretto, testi e ReplayGain.'),
            ('In riproduzione', 'Copertine sempre', 'in primo piano.', 'Testi sincronizzati, Chromecast e AirPlay, timer e coda modificabile.'),
            ('EQ 10 Bande e Crossfade', 'Regola ogni banda', 'in tempo reale.', 'Equalizzatore a 10 bande con preset, preamplificatore e crossfade.'),
            ('Ascolto offline', 'Porta i tuoi album', 'sempre con te.', 'Scarica brani, album, artisti e playlist con la qualità che preferisci.'),
            ('Ricerca Rapida', 'Trova ogni brano', 'in un secondo.', 'Cerca brani, album, artisti e playlist in tutto il tuo server.'),
            ('Coda dal Vivo', 'Organizza la coda', 'a modo tuo.', 'Modifica playlist, cambia account e sincronizza i preferiti.'),
        ],
        "Mac": [
            ('macOS Nativo', 'Lettore nativo ', 'per il tuo Mac.', 'FLAC diretto, Download offline con qualità, testi e ReplayGain.'),
            ('EQ 10 Bande e Crossfade', 'Equalizzatore a 10 ', 'bande e crossfade.', 'Cursori in tempo reale, preset, preampli e transizioni fluide.'),
            ('Libreria Completa', 'Esplora tutti gli ', 'album e artisti.', 'Tabella ordinabile, modifica completa delle playlist, account e filtri.'),
            ('Ricerca Istantanea', 'Cerca su tutto ', 'il tuo server.', 'Scorciatoie, timer, tasti multimediali e passaggio da iPhone.'),
            ('Trascina in Coda', 'Modifica la coda ', 'dal vivo.', 'Ispettore di coda e testi sincronizzati con la tua libreria.'),
        ],
        "TV": [
            ('Apple TV Nativo', 'La tua musica ', 'su Apple TV.', 'Modalità Ambiente, testi sincronizzati, timer e Siri Remote.'),
            ('EQ 10 Bande e Crossfade', 'Equalizzatore a 10 ', 'bande su Apple TV.', 'Preset, preamplificatore, crossfade e avanzamento 2×–4× sulla timeline.'),
            ('Grande Schermo', 'Scaffali creati ', 'per il salotto.', 'Ascolti recenti, nuovi album, preferiti, multi-account e mix.'),
            ('In riproduzione', 'Copertine nitide e ', 'timeline precisa.', 'Gestione coda, ReplayGain e passaggio immediato da iPhone.'),
        ],
        "Watch": [
            ('Apple Watch', 'Controllo dal', 'tuo polso.', ''),
            ('In Coda', 'Scegli il', 'prossimo brano.', ''),
            ('Accesso Rapido', 'Preferiti e', 'playlist.', ''),
        ],
    },
    "no": {
        "iPhone": [
            ('Ephyrio for Jellyfin', 'Musikken din,', 'fra egen server.', 'Direkte FLAC, sangtekster, ReplayGain og søvntimer — helt gratis.'),
            ('10-bånds EQ & Crossfade', 'Form lyden din', 'i sanntid.', '10-bånds equalizer med forhåndsinnstillinger, forforsterker og crossfade.'),
            ('Offline-lytting', 'Musikken din,', 'også offline.', 'Last ned låter, album, artister og lister med valgfri lydkvalitet.'),
            ('CarPlay og Siri', 'Laget for', 'CarPlay og Siri.', 'A–Å-bibliotek, spillelister, Snarveier og håndfri stemmestyring.'),
            ('Universell Apple-app', 'iPhone, iPad,', 'Mac og Apple TV.', 'Én nativ app med widgeter, Apple Watch, Chromecast og fjernstyring.'),
            ('Kø og Hurtigsøk', 'Lynraskt søk.', 'Kø i sanntid.', 'Rediger lister og kø, strøm via AirPlay og synkroniser med Jellyfin.'),
        ],
        "iPad": [
            ('Ephyrio for Jellyfin', 'Biblioteket ditt,', 'nativt på iPad.', 'Rask navigering med direkte FLAC, sangtekster og ReplayGain.'),
            ('Spiller nå', 'Albumomslag i', 'fokus.', 'Sangtekster, Chromecast og AirPlay, søvntimer og redigerbar kø.'),
            ('10-bånds EQ & Crossfade', 'Juster hvert bånd', 'i sanntid.', '10-bånds equalizer med forhåndsinnstillinger, forforsterker og crossfade.'),
            ('Offline-lytting', 'Ta albumene med', 'overalt offline.', 'Last ned sanger, album, artister og lister i valgfri lydkvalitet.'),
            ('Hurtigsøk', 'Finn enhver låt', 'på sekunder.', 'Søk i sanger, album, artister og spillelister på hele serveren.'),
            ('Kø i Sanntid', 'Form køen din', 'slik du vil.', 'Rediger lister, bytt konto og synkroniser favoritter med Jellyfin.'),
        ],
        "Mac": [
            ('Nativ macOS', 'Nativ spiller ', 'for din Mac.', 'Direkte FLAC, offline-nedlastinger med kvalitet, sangtekster & ReplayGain.'),
            ('10-bånds EQ & Crossfade', 'Sanntids 10-bånds ', 'EQ og crossfade.', 'Direkte frekvensspaker, forhåndsinnstillinger, forforsterker og crossfade.'),
            ('Fullt Bibliotek', 'Utforsk alle ', 'album og artister.', 'Sorterbar tabell, full spillelistredigering, kontoer og filtre.'),
            ('Hurtigsøk', 'Søk gjennom ', 'hele serveren.', 'Hurtigtaster, søvntimer, medietaster og fjernstyring fra iPhone.'),
            ('Dra og Slipp', 'Rediger køen ', 'i sanntid.', 'Kø- og sangtekstpanel synkronisert med biblioteket ditt.'),
        ],
        "TV": [
            ('Nativ Apple TV', 'Musikken din ', 'på Apple TV.', 'Ambient-modus, synkroniserte sangtekster, søvntimer og Siri Remote.'),
            ('10-bånds EQ & Crossfade', '10-bånds equalizer ', 'på Apple TV.', 'Forhåndsinnstillinger, forforsterker, crossfade og 2×–4× spoling.'),
            ('Storskjerm', 'Hyller laget ', 'for stua.', 'Nylig spilt, nye album, favoritter, flere kontoer og mikser.'),
            ('Spiller nå', 'Skarpe omslag og ', 'tidslinje.', 'Køkontroll, ReplayGain og direkte overføring fra iPhone.'),
        ],
        "Watch": [
            ('Apple Watch', 'Styring rett', 'fra håndleddet.', ''),
            ('Neste i køen', 'Hopp til', 'hvilken låt.', ''),
            ('Hurtigvalg', 'Favoritter og', 'spillelister.', ''),
        ],
    },
}
CARPLAY_LABELS = {
    "en-US": ("CarPlay", "Home", "Library", "Playlists", "Search", "“Hey Siri, play Nova Reyes on Ephyrio”"),
    "en-GB": ("CarPlay", "Home", "Library", "Playlists", "Search", "“Hey Siri, play Nova Reyes on Ephyrio”"),
    "pt-BR": ("CarPlay", "Início", "Biblioteca", "Playlists", "Busca", "“E aí Siri, toque Nova Reyes no Ephyrio”"),
    "es-ES": ("CarPlay", "Inicio", "Biblioteca", "Listas", "Buscar", "“Oye Siri, pon Nova Reyes en Ephyrio”"),
    "es-MX": ("CarPlay", "Inicio", "Biblioteca", "Playlists", "Buscar", "“Oye Siri, pon Nova Reyes en Ephyrio”"),
    "de-DE": ("CarPlay", "Start", "Mediathek", "Playlists", "Suche", "„Hey Siri, spiel Nova Reyes auf Ephyrio“"),
    "fr-FR": ("CarPlay", "Accueil", "Bibliothèque", "Playlists", "Recherche", "« Dis Siri, joue Nova Reyes sur Ephyrio »"),
    "it": ("CarPlay", "Home", "Libreria", "Playlist", "Cerca", "“Ehi Siri, riproduci Nova Reyes su Ephyrio”"),
    "no": ("CarPlay", "Hjem", "Bibliotek", "Lister", "Søk", "«Hei Siri, spill Nova Reyes på Ephyrio»"),
}


def b64_uri(path: Path, mime: str = "image/png") -> str:
    return f"data:{mime};base64,{base64.b64encode(path.read_bytes()).decode('ascii')}"


def jelly_svg(cls: str, uid: str) -> str:
    """Faithful Ephyrio jellyfish mascot with unique gradient IDs per HTML document."""
    return f"""
<svg xmlns="http://www.w3.org/2000/svg" viewBox="160 120 704 620" class="{cls}">
  <defs>
    <linearGradient id="bell-{uid}" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#4fe09a"/>
      <stop offset="1" stop-color="#0f7a45"/>
    </linearGradient>
    <linearGradient id="tent-{uid}" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#2bb673"/>
      <stop offset="1" stop-color="#2bb673" stop-opacity=".35"/>
    </linearGradient>
  </defs>
  <g>
    <g stroke="url(#tent-{uid})" stroke-width="34" stroke-linecap="round" fill="none">
      <path d="M 392 565.0 C 348 600.7 436 625.9 392 659.5 C 372 675.5 394 684.7 384 697.3"/>
      <path d="M 472 569.2 C 436 604.9 508 630.1 472 663.7 C 456 678.8 476 688.1 468 707.8"/>
      <path d="M 552 569.2 C 588 604.9 516 630.1 552 663.7 C 568 678.8 548 688.1 556 707.8"/>
      <path d="M 632 565.0 C 676 600.7 588 625.9 632 659.5 C 652 675.5 630 684.7 640 697.3"/>
    </g>
    <path d="M252 520 C252 320 372 205 512 205 C652 205 772 320 772 520 Q740 578 700 542 Q660 594 620 548 Q580 598 540 550 Q512 584 484 550 Q444 598 404 548 Q364 594 324 542 Q284 578 252 520 Z" fill="url(#bell-{uid})"/>
    <path d="M338 400 C362 330 420 290 480 276" fill="none" stroke="#fff" stroke-opacity=".42" stroke-width="22" stroke-linecap="round"/>
    <path d="M230 480 C205 62 819 62 794 480" fill="none" stroke="#e9c46a" stroke-width="30" stroke-linecap="round"/>
    <rect x="190" y="425" width="86" height="150" rx="40" fill="#1c211e" stroke="#e9c46a" stroke-width="16"/>
    <rect x="748" y="425" width="86" height="150" rx="40" fill="#1c211e" stroke="#e9c46a" stroke-width="16"/>
    <g fill="none" stroke="#0a3d23" stroke-width="20" stroke-linecap="round">
      <path d="M392 430 Q422 392 452 430"/>
      <path d="M572 430 Q602 392 632 430"/>
      <path d="M446 478 Q512 548 578 478"/>
    </g>
    <circle cx="372" cy="486" r="28" fill="#e9c46a" opacity=".52"/>
    <circle cx="652" cy="486" r="28" fill="#e9c46a" opacity=".52"/>
  </g>
</svg>
"""


def grain_svg(w: int, h: int) -> str:
    return f"""
<svg class="grain" xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}">
  <filter id="noiseFilter">
    <feTurbulence type="fractalNoise" baseFrequency="0.82" numOctaves="3" stitchTiles="stitch"/>
  </filter>
  <rect width="100%" height="100%" filter="url(#noiseFilter)"/>
</svg>
"""


def ocean_bg_svg(w: int, h: int, uid: str, variant: str = "portrait") -> str:
    """Organic deep sea-pine underwater layers, sunlit rays, wave contours, and subtle bubbles."""
    if variant == "portrait":
        return f"""
<svg class="bg-ocean" viewBox="0 0 {w} {h}" preserveAspectRatio="none" fill="none" xmlns="http://www.w3.org/2000/svg">
  <defs>
    <linearGradient id="ray-{uid}" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#8ae8ba"/>
      <stop offset="1" stop-color="#102a20" stop-opacity="0"/>
    </linearGradient>
  </defs>
  <polygon points="{int(w*0.68)},-20 {w+40},-20 {int(w*0.80)},{int(h*0.44)} {int(w*0.46)},{int(h*0.44)}" fill="url(#ray-{uid})" opacity="0.16"/>
  <polygon points="{int(w*0.46)},-20 {int(w*0.65)},-20 {int(w*0.35)},{int(h*0.40)} {int(w*0.18)},{int(h*0.40)}" fill="url(#ray-{uid})" opacity="0.09"/>
  <path d="M-40 {int(h*0.41)} C{int(w*0.20)} {int(h*0.37)} {int(w*0.41)} {int(h*0.44)} {int(w*0.66)} {int(h*0.40)} C{int(w*0.82)} {int(h*0.37)} {int(w*0.93)} {int(h*0.39)} {w+40} {int(h*0.40)} L{w+40} {h+40} L-40 {h+40} Z" fill="#143628" fill-opacity="0.72"/>
  <path d="M-40 {int(h*0.56)} C{int(w*0.23)} {int(h*0.51)} {int(w*0.48)} {int(h*0.59)} {int(w*0.75)} {int(h*0.54)} C{int(w*0.88)} {int(h*0.51)} {int(w*0.96)} {int(h*0.52)} {w+40} {int(h*0.54)} L{w+40} {h+40} L-40 {h+40} Z" fill="#194432" fill-opacity="0.52"/>
  <path d="M-40 {int(h*0.73)} C{int(w*0.26)} {int(h*0.69)} {int(w*0.51)} {int(h*0.77)} {int(w*0.80)} {int(h*0.72)} C{int(w*0.91)} {int(h*0.70)} {int(w*0.98)} {int(h*0.71)} {w+40} {int(h*0.72)} L{w+40} {h+40} L-40 {h+40} Z" fill="#0d2219" fill-opacity="0.78"/>
  <path d="M-30 {int(h*0.39)} C{int(w*0.22)} {int(h*0.35)} {int(w*0.42)} {int(h*0.42)} {int(w*0.67)} {int(h*0.37)} C{int(w*0.82)} {int(h*0.35)} {int(w*0.94)} {int(h*0.36)} {w+30} {int(h*0.38)}" stroke="#4fe09a" stroke-opacity="0.22" stroke-width="5" stroke-linecap="round"/>
  <path d="M-30 {int(h*0.40)} C{int(w*0.22)} {int(h*0.36)} {int(w*0.42)} {int(h*0.43)} {int(w*0.67)} {int(h*0.38)} C{int(w*0.82)} {int(h*0.36)} {int(w*0.94)} {int(h*0.37)} {w+30} {int(h*0.39)}" stroke="#e9c46a" stroke-opacity="0.18" stroke-width="3" stroke-linecap="round"/>
  <circle cx="{int(w*0.87)}" cy="{int(h*0.165)}" r="18" fill="#e9c46a" fill-opacity="0.32"/>
  <circle cx="{int(w*0.915)}" cy="{int(h*0.14)}" r="11" fill="#4fe09a" fill-opacity="0.32"/>
  <circle cx="{int(w*0.83)}" cy="{int(h*0.187)}" r="9" fill="#f4f1e8" fill-opacity="0.22"/>
  <circle cx="{int(w*0.095)}" cy="{int(h*0.35)}" r="16" fill="#4fe09a" fill-opacity="0.25"/>
  <circle cx="{int(w*0.135)}" cy="{int(h*0.325)}" r="9" fill="#e9c46a" fill-opacity="0.32"/>
  <circle cx="{int(w*0.91)}" cy="{int(h*0.455)}" r="14" fill="#4fe09a" fill-opacity="0.22"/>
</svg>
"""
    # Landscape (Mac 1280x800, TV 1920x1080)
    return f"""
<svg class="bg-ocean" viewBox="0 0 {w} {h}" preserveAspectRatio="none" fill="none" xmlns="http://www.w3.org/2000/svg">
  <defs>
    <linearGradient id="ray-{uid}" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#8ae8ba"/>
      <stop offset="1" stop-color="#102a20" stop-opacity="0"/>
    </linearGradient>
  </defs>
  <polygon points="{int(w*0.72)},-20 {w+30},-20 {int(w*0.80)},{int(h*0.82)} {int(w*0.56)},{int(h*0.82)}" fill="url(#ray-{uid})" opacity="0.15"/>
  <polygon points="{int(w*0.52)},-20 {int(w*0.66)},-20 {int(w*0.44)},{int(h*0.78)} {int(w*0.30)},{int(h*0.78)}" fill="url(#ray-{uid})" opacity="0.08"/>
  <path d="M-30 {int(h*0.46)} C{int(w*0.24)} {int(h*0.38)} {int(w*0.48)} {int(h*0.52)} {int(w*0.76)} {int(h*0.44)} C{int(w*0.89)} {int(h*0.40)} {int(w*0.96)} {int(h*0.42)} {w+30} {int(h*0.45)} L{w+30} {h+30} L-30 {h+30} Z" fill="#143628" fill-opacity="0.72"/>
  <path d="M-30 {int(h*0.66)} C{int(w*0.28)} {int(h*0.58)} {int(w*0.56)} {int(h*0.72)} {int(w*0.84)} {int(h*0.64)} C{int(w*0.94)} {int(h*0.60)} {int(w*0.98)} {int(h*0.62)} {w+30} {int(h*0.64)} L{w+30} {h+30} L-30 {h+30} Z" fill="#194432" fill-opacity="0.50"/>
  <path d="M-30 {int(h*0.43)} C{int(w*0.25)} {int(h*0.35)} {int(w*0.49)} {int(h*0.49)} {int(w*0.77)} {int(h*0.41)} C{int(w*0.89)} {int(h*0.37)} {int(w*0.96)} {int(h*0.39)} {w+30} {int(h*0.42)}" stroke="#4fe09a" stroke-opacity="0.22" stroke-width="3" stroke-linecap="round"/>
  <path d="M-30 {int(h*0.45)} C{int(w*0.25)} {int(h*0.37)} {int(w*0.49)} {int(h*0.51)} {int(w*0.77)} {int(h*0.43)} C{int(w*0.89)} {int(h*0.39)} {int(w*0.96)} {int(h*0.41)} {w+30} {int(h*0.44)}" stroke="#e9c46a" stroke-opacity="0.18" stroke-width="2" stroke-linecap="round"/>
  <circle cx="{int(w*0.935)}" cy="{int(h*0.23)}" r="{max(7, int(h*0.011))}" fill="#e9c46a" fill-opacity="0.34"/>
  <circle cx="{int(w*0.955)}" cy="{int(h*0.18)}" r="{max(5, int(h*0.007))}" fill="#4fe09a" fill-opacity="0.34"/>
  <circle cx="{int(w*0.045)}" cy="{int(h*0.58)}" r="{max(6, int(h*0.009))}" fill="#4fe09a" fill-opacity="0.24"/>
  <circle cx="{int(w*0.068)}" cy="{int(h*0.52)}" r="{max(4, int(h*0.006))}" fill="#e9c46a" fill-opacity="0.30"/>
</svg>
"""


BASE_CSS = """
* { box-sizing: border-box; margin: 0; padding: 0; }
html, body {
  overflow: hidden;
  font-family: -apple-system, BlinkMacSystemFont, "SF Pro Display", "Helvetica Neue", sans-serif;
  -webkit-font-smoothing: antialiased;
}
.canvas {
  position: relative;
  overflow: hidden;
  background: linear-gradient(170deg, #102a20 0%, #0b1f17 48%, #091410 100%);
}
.bg-ocean {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
  z-index: 1;
}
.grain {
  position: absolute;
  inset: 0;
  pointer-events: none;
  z-index: 50;
  opacity: 0.045;
  mix-blend-mode: overlay;
}
/* Titanium iPhone hardware frame */
.phone-shell {
  position: relative;
  border-radius: 108px;
  padding: 20px;
  background: linear-gradient(145deg, #4b5650 0%, #202723 32%, #131815 72%, #353f39 100%);
  box-shadow:
    inset 0 2px 3px rgba(255, 255, 255, 0.25),
    inset 0 -2px 4px rgba(0, 0, 0, 0.8),
    0 50px 120px rgba(0, 0, 0, 0.65),
    0 14px 36px rgba(0, 0, 0, 0.45);
}
.phone-shell::before {
  content: "";
  position: absolute;
  right: -6px;
  top: 410px;
  width: 6px;
  height: 150px;
  border-radius: 0 4px 4px 0;
  background: linear-gradient(180deg, #434a46, #242826);
}
.phone-shell::after {
  content: "";
  position: absolute;
  left: -6px;
  top: 340px;
  width: 6px;
  height: 92px;
  border-radius: 4px 0 0 4px;
  background: linear-gradient(180deg, #434a46, #242826);
  box-shadow: 0 120px 0 #2d3330, 0 -92px 0 -1px #363c38;
}
.phone-screen-wrap {
  position: relative;
  width: 100%;
  height: 100%;
  border-radius: 90px;
  overflow: hidden;
  background: #0d100e;
  box-shadow: inset 0 0 0 2px rgba(0, 0, 0, 0.85);
}
.phone-screen {
  width: 100%;
  height: 100%;
  object-fit: cover;
  object-position: top center;
  display: block;
}
.dynamic-island {
  position: absolute;
  top: 26px;
  left: 50%;
  transform: translateX(-50%);
  width: 236px;
  height: 66px;
  border-radius: 36px;
  background: #050605;
  box-shadow: inset 0 0 0 1px rgba(255, 255, 255, 0.05);
  z-index: 5;
}
.dynamic-island::after {
  content: "";
  position: absolute;
  right: 22px;
  top: 50%;
  transform: translateY(-50%);
  width: 22px;
  height: 22px;
  border-radius: 50%;
  background: radial-gradient(circle at 35% 35%, #233b4a, #080d12 70%);
}
"""


def prepare_mac_captures(tmp_root: Path) -> Path:
    """Use freshly captured native Mac screenshots directly (real demo covers are bundled in StoreCaptureMode)."""
    return CAPTURES / "Mac"

def iphone_header_html(eyebrow: str, line1: str, line2: str, subtitle: str, uid: str, hl_size: int | None = None) -> str:
    size_attr = f' style="font-size:{hl_size}px"' if hl_size is not None else ""
    return f"""
    <div class="header">
      <div class="eyebrow-row">
        <span class="eyebrow-line"></span>
        <span class="eyebrow">{html.escape(eyebrow)}</span>
      </div>
      <h1 class="headline"{size_attr}><span class="hl-line">{html.escape(line1)}</span><br><span class="hl-line mint">{html.escape(line2)}</span></h1>
      <p class="subtitle">{html.escape(subtitle)}</p>
    </div>
    <div class="mascot-float">
      {jelly_svg("mascot", uid)}
    </div>
    """


def render_iphone_html(locale: str, idx: int, spec: tuple[str, str, str, str], mac_dir: Path) -> str:
    w, h = 1206, 2622
    eyebrow, line1, line2, subtitle = spec
    cap_loc = CAPTURE_LOCALE[locale]
    iphone_dir = CAPTURES / "iPhone" / cap_loc
    tv_dir = CAPTURES / "TV" / cap_loc
    uid = f"ip-{locale}-{idx}"

    # Keep line1 well clear of the top-right jellyfish mascot (which starts at x=930px)
    # and keep line2 on a single clean mint line across all 9 locales.
    max_hl_len = max(len(line1), len(line2))
    if len(line1) >= 16 or max_hl_len >= 19:
        hl_size = 74
    elif max_hl_len >= 16:
        hl_size = 84
    else:
        hl_size = 96

    extra_css = """
html, body, .canvas { width: 1206px; height: 2622px; }
.header {
  position: relative;
  z-index: 10;
  padding: 118px 96px 0;
  display: flex;
  flex-direction: column;
  align-items: flex-start;
}
.eyebrow-row {
  display: flex;
  align-items: center;
  gap: 18px;
  margin-bottom: 26px;
}
.eyebrow-line {
  width: 44px;
  height: 5px;
  border-radius: 3px;
  background: #e9c46a;
}
.eyebrow {
  font-family: "SF Pro Rounded", -apple-system, sans-serif;
  font-size: 32px;
  font-weight: 700;
  color: #e9c46a;
  letter-spacing: 0.01em;
}
.headline {
  font-family: "SF Pro Rounded", "SF Pro Display", -apple-system, sans-serif;
  font-size: 94px;
  font-weight: 800;
  line-height: 1.06;
  letter-spacing: -0.032em;
  color: #f4f1e8;
  max-width: 820px;
}
.hl-line { white-space: nowrap; }
.headline .mint { color: #5ce5a3; }
.subtitle {
  margin-top: 28px;
  font-size: 38px;
  font-weight: 450;
  line-height: 1.36;
  color: #a9bfb3;
  max-width: 810px;
}
.mascot-float {
  position: absolute;
  top: 102px;
  right: 64px;
  width: 212px;
  height: 190px;
  z-index: 22;
  transform: rotate(-8deg);
  filter: drop-shadow(0 20px 30px rgba(0, 0, 0, 0.36));
}
.mascot { width: 100%; height: 100%; }
"""

    if idx == 0:
        shot = b64_uri(iphone_dir / "03-player.png")
        extra_css += """
.phone-stage {
  position: absolute; left: 50%; top: 730px;
  transform: translateX(-50%) rotate(-1.4deg);
  width: 920px; height: 1980px; z-index: 15;
}
.phone-shell { width: 100%; height: 100%; }
"""
        body = f"""
  <div class="phone-stage"><div class="phone-shell"><div class="phone-screen-wrap">
    <div class="dynamic-island"></div>
    <img class="phone-screen" src="{shot}" alt="Now Playing"/>
  </div></div></div>"""
    elif idx == 1:
        shot = b64_uri(iphone_dir / "06-equalizer.png")
        extra_css += """
.phone-stage {
  position: absolute; left: 50%; top: 730px;
  transform: translateX(-50%) rotate(1.4deg);
  width: 920px; height: 1980px; z-index: 15;
}
.phone-shell { width: 100%; height: 100%; }
"""
        body = f"""
  <div class="phone-stage"><div class="phone-shell"><div class="phone-screen-wrap">
    <div class="dynamic-island"></div>
    <img class="phone-screen" src="{shot}" alt="10-Band Equalizer"/>
  </div></div></div>"""
    elif idx == 2:
        shot = b64_uri(iphone_dir / "05-downloads.png")
        extra_css += """
.phone-stage {
  position: absolute; left: 50%; top: 730px;
  transform: translateX(-50%) rotate(1.4deg);
  width: 920px; height: 1980px; z-index: 15;
}
.phone-shell { width: 100%; height: 100%; }
"""
        body = f"""
  <div class="phone-stage"><div class="phone-shell"><div class="phone-screen-wrap">
    <div class="dynamic-island"></div>
    <img class="phone-screen" src="{shot}" alt="Offline Downloads"/>
  </div></div></div>"""
    elif idx == 3:
        cp_title, t_home, t_lib, t_pl, t_search, siri_quote = CARPLAY_LABELS[locale]
        cover_uri = b64_uri(COVERS / "glass-tides.png")
        home_uri = b64_uri(iphone_dir / "01-home.png")
        logo_uri = b64_uri(LOGO, "image/svg+xml")
        extra_css += """
.carplay-card {
  position: absolute;
  left: 78px;
  top: 660px;
  width: 1050px;
  height: 492px;
  border-radius: 42px;
  background: rgba(17, 26, 21, 0.88);
  border: 2px solid rgba(255, 255, 255, 0.10);
  box-shadow: 0 36px 80px rgba(0, 0, 0, 0.55), inset 0 1px 0 rgba(255, 255, 255, 0.12);
  padding: 28px 34px;
  z-index: 16;
  display: flex;
  flex-direction: column;
  justify-content: space-between;
}
.cp-bar {
  display: flex;
  align-items: center;
  justify-content: space-between;
  background: rgba(255, 255, 255, 0.05);
  border-radius: 22px;
  padding: 12px 24px;
}
.cp-brand { display: flex; align-items: center; gap: 14px; font-size: 26px; font-weight: 700; color: #f4f1e8; }
.cp-brand img { width: 42px; height: 38px; }
.cp-tabs { display: flex; align-items: center; gap: 28px; font-size: 23px; font-weight: 600; color: #9db0a5; }
.cp-tab-active { color: #5ce5a3; font-weight: 700; }
.cp-main { display: flex; align-items: center; gap: 40px; padding: 6px 8px 4px; }
.cp-art { width: 324px; height: 324px; border-radius: 26px; object-fit: cover; box-shadow: 0 18px 40px rgba(0,0,0,0.45); }
.cp-info { flex: 1; }
.cp-track { font-size: 50px; font-weight: 800; color: #f4f1e8; letter-spacing: -0.02em; }
.cp-artist { font-size: 32px; font-weight: 500; color: #a9bfb3; margin-top: 6px; }
.cp-progress { margin-top: 30px; height: 10px; border-radius: 5px; background: rgba(255, 255, 255, 0.12); overflow: hidden; }
.cp-progress-fill { width: 44%; height: 100%; border-radius: 5px; background: linear-gradient(90deg, #2bb673, #5ce5a3); }
.cp-controls { margin-top: 32px; display: flex; align-items: center; justify-content: center; gap: 38px; }
.cp-btn-sm { width: 66px; height: 66px; border-radius: 50%; background: rgba(255, 255, 255, 0.09); display: flex; align-items: center; justify-content: center; }
.cp-btn-lg { width: 92px; height: 92px; border-radius: 50%; background: #5ce5a3; display: flex; align-items: center; justify-content: center; box-shadow: 0 10px 24px rgba(43, 182, 115, 0.32); }
.siri-bar {
  position: absolute;
  left: 96px;
  top: 1192px;
  width: 1014px;
  height: 112px;
  border-radius: 32px;
  background: rgba(20, 32, 26, 0.86);
  border: 1.5px solid rgba(233, 196, 106, 0.35);
  box-shadow: 0 24px 50px rgba(0, 0, 0, 0.45);
  display: flex;
  align-items: center;
  gap: 24px;
  padding: 0 34px;
  z-index: 16;
}
.siri-orb {
  width: 52px; height: 52px; border-radius: 50%; flex-shrink: 0;
  background: radial-gradient(circle at 35% 35%, #8ef5c0 0%, #2bb673 55%, #0f4c2f 100%);
  box-shadow: 0 0 24px rgba(92, 229, 163, 0.45);
}
.siri-text { font-size: 32px; font-weight: 600; color: #f4f1e8; letter-spacing: -0.01em; }
.phone-companion {
  position: absolute;
  left: 50%;
  top: 1362px;
  transform: translateX(-50%);
  width: 850px;
  height: 1830px;
  z-index: 15;
}
.phone-companion .phone-shell { width: 100%; height: 100%; border-radius: 96px; padding: 18px; }
.phone-companion .phone-screen-wrap { border-radius: 80px; }
.phone-companion .dynamic-island { top: 22px; width: 210px; height: 58px; }
"""
        body = f"""
  <div class="carplay-card">
    <div class="cp-bar">
      <div class="cp-brand"><img src="{logo_uri}" alt="Ephyrio"/><span>{html.escape(cp_title)}</span></div>
      <div class="cp-tabs">
        <span class="cp-tab-active">{html.escape(t_home)}</span>
        <span>{html.escape(t_lib)}</span>
        <span>{html.escape(t_pl)}</span>
        <span>{html.escape(t_search)}</span>
      </div>
    </div>
    <div class="cp-main">
      <img class="cp-art" src="{cover_uri}" alt="Glass Tides"/>
      <div class="cp-info">
        <div class="cp-track">Low Tide</div>
        <div class="cp-artist">Nova Reyes · Glass Tides</div>
        <div class="cp-progress"><div class="cp-progress-fill"></div></div>
        <div class="cp-controls">
          <div class="cp-btn-sm"><svg width="24" height="24" viewBox="0 0 24 24"><polygon points="17,5 6,12 17,19" fill="#f4f1e8"/></svg></div>
          <div class="cp-btn-lg"><svg width="32" height="32" viewBox="0 0 32 32"><rect x="8" y="6" width="5.5" height="20" rx="2" fill="#091410"/><rect x="18.5" y="6" width="5.5" height="20" rx="2" fill="#091410"/></svg></div>
          <div class="cp-btn-sm"><svg width="24" height="24" viewBox="0 0 24 24"><polygon points="7,5 18,12 7,19" fill="#f4f1e8"/></svg></div>
        </div>
      </div>
    </div>
  </div>
  <div class="siri-bar">
    <div class="siri-orb"></div>
    <div class="siri-text">{html.escape(siri_quote)}</div>
  </div>
  <div class="phone-companion"><div class="phone-shell"><div class="phone-screen-wrap">
    <div class="dynamic-island"></div>
    <img class="phone-screen" src="{home_uri}" alt="Ephyrio Home"/>
  </div></div></div>"""
    elif idx == 4:
        mac_uri = b64_uri(mac_dir / cap_loc / "02-albums.png")
        tv_uri = b64_uri(tv_dir / "04-player.png")
        phone_uri = b64_uri(iphone_dir / "03-player.png")
        extra_css += """
.mac-frame {
  position: absolute;
  left: 72px;
  top: 668px;
  width: 1062px;
  height: 664px;
  border-radius: 28px;
  padding: 8px;
  background: linear-gradient(145deg, #4b5650, #1c221f);
  box-shadow: 0 40px 90px rgba(0, 0, 0, 0.60);
  z-index: 14;
}
.mac-frame img { width: 100%; height: 100%; border-radius: 21px; display: block; object-fit: cover; }
.tv-frame {
  position: absolute;
  left: 72px;
  top: 1388px;
  width: 960px;
  height: 540px;
  border-radius: 26px;
  padding: 8px;
  background: linear-gradient(145deg, #424d47, #191e1b);
  box-shadow: 0 40px 90px rgba(0, 0, 0, 0.62);
  z-index: 15;
}
.tv-frame img { width: 100%; height: 100%; border-radius: 20px; display: block; object-fit: cover; }
.mini-phone {
  position: absolute;
  right: 54px;
  top: 1572px;
  width: 454px;
  height: 980px;
  transform: rotate(2deg);
  z-index: 19;
}
.mini-phone .phone-shell { width: 100%; height: 100%; border-radius: 72px; padding: 14px; }
.mini-phone .phone-screen-wrap { border-radius: 58px; }
.mini-phone .dynamic-island { top: 16px; width: 120px; height: 34px; border-radius: 20px; }
.mini-phone .dynamic-island::after { right: 12px; width: 12px; height: 12px; }
.mini-phone .phone-shell::before, .mini-phone .phone-shell::after { display: none; }
.eco-list {
  position: absolute;
  left: 88px;
  top: 2005px;
  width: 570px;
  z-index: 16;
  display: flex;
  flex-direction: column;
  gap: 36px;
}
.eco-item { border-left: 4px solid #e9c46a; padding-left: 24px; }
.eco-title { font-family: "SF Pro Rounded", sans-serif; font-size: 36px; font-weight: 800; color: #f4f1e8; }
.eco-desc { font-size: 27px; font-weight: 450; color: #a9bfb3; margin-top: 4px; }
"""
        body = f"""
  <div class="mac-frame"><img src="{mac_uri}" alt="Ephyrio macOS"/></div>
  <div class="tv-frame"><img src="{tv_uri}" alt="Ephyrio Apple TV"/></div>
  <div class="eco-list">
    <div class="eco-item"><div class="eco-title">iPhone &amp; iPad</div><div class="eco-desc">Offline · CarPlay · Siri · AirPlay</div></div>
    <div class="eco-item"><div class="eco-title">Mac</div><div class="eco-desc">Track Table · Drag &amp; Drop · Shortcuts</div></div>
    <div class="eco-item"><div class="eco-title">Apple TV</div><div class="eco-desc">Siri Remote · Big-Screen Artwork</div></div>
  </div>
  <div class="mini-phone"><div class="phone-shell"><div class="phone-screen-wrap">
    <div class="dynamic-island"></div>
    <img class="phone-screen" src="{phone_uri}" alt="Ephyrio iPhone"/>
  </div></div></div>"""
    else:
        search_uri = b64_uri(iphone_dir / "02-search.png")
        queue_uri = b64_uri(iphone_dir / "04-queue.png")
        extra_css += """
.phone-back {
  position: absolute; left: 44px; top: 820px; width: 675px; height: 1460px;
  transform: rotate(-3deg); z-index: 12;
}
.phone-front {
  position: absolute; right: 38px; top: 750px; width: 785px; height: 1700px;
  transform: rotate(2deg); z-index: 18;
}
.phone-back .phone-shell { width: 100%; height: 100%; border-radius: 90px; padding: 16px; }
.phone-back .phone-screen-wrap { border-radius: 76px; }
.phone-back .dynamic-island { top: 20px; width: 176px; height: 50px; }
.phone-front .phone-shell { width: 100%; height: 100%; border-radius: 98px; padding: 18px; }
.phone-front .phone-screen-wrap { border-radius: 82px; }
.phone-front .dynamic-island { top: 22px; width: 198px; height: 56px; }
"""
        body = f"""
  <div class="phone-back"><div class="phone-shell"><div class="phone-screen-wrap">
    <div class="dynamic-island"></div>
    <img class="phone-screen" src="{search_uri}" alt="Instant Search"/>
  </div></div></div>
  <div class="phone-front"><div class="phone-shell"><div class="phone-screen-wrap">
    <div class="dynamic-island"></div>
    <img class="phone-screen" src="{queue_uri}" alt="Live Queue"/>
  </div></div></div>"""

    return f"""<!doctype html><html><head><meta charset="utf-8"><style>{BASE_CSS}{extra_css}</style></head>
<body><div class="canvas">
  {ocean_bg_svg(w, h, uid, "portrait")}
  {iphone_header_html(eyebrow, line1, line2, subtitle, uid, hl_size)}
  {body}
  {grain_svg(w, h)}
</div></body></html>"""


def render_ipad_html(locale: str, idx: int, spec: tuple[str, str, str, str]) -> str:
    w, h = 2064, 2752
    eyebrow, line1, line2, subtitle = spec
    cap_loc = CAPTURE_LOCALE[locale]
    files = ["01-home.png", "03-player.png", "06-equalizer.png", "05-downloads.png", "02-search.png", "04-queue.png"]
    shot_uri = b64_uri(CAPTURES / "iPad" / cap_loc / files[idx])
    uid = f"ipad-{locale}-{idx}"
    tilt = "-0.8deg" if idx % 2 == 0 else "0.8deg"

    extra_css = f"""
html, body, .canvas {{ width: 2064px; height: 2752px; }}
.header {{
  position: relative;
  z-index: 10;
  padding: 112px 132px 0;
  display: flex;
  flex-direction: column;
  align-items: flex-start;
}}
.eyebrow-row {{ display: flex; align-items: center; gap: 22px; margin-bottom: 28px; }}
.eyebrow-line {{ width: 54px; height: 6px; border-radius: 3px; background: #e9c46a; }}
.eyebrow {{
  font-family: "SF Pro Rounded", -apple-system, sans-serif;
  font-size: 38px; font-weight: 700; color: #e9c46a;
}}
.headline {{
  font-family: "SF Pro Rounded", "SF Pro Display", -apple-system, sans-serif;
  font-size: 116px; font-weight: 800; line-height: 1.04; letter-spacing: -0.032em;
  color: #f4f1e8; max-width: 1460px;
}}
.headline .mint {{ color: #5ce5a3; }}
.subtitle {{
  margin-top: 28px; font-size: 46px; font-weight: 450; line-height: 1.34;
  color: #a9bfb3; max-width: 1380px;
}}
.mascot-float {{
  position: absolute; top: 106px; right: 116px; width: 310px; height: 276px;
  z-index: 20; transform: rotate(-8deg);
  filter: drop-shadow(0 24px 36px rgba(0, 0, 0, 0.36));
}}
.mascot {{ width: 100%; height: 100%; }}
.ipad-stage {{
  position: absolute; left: 50%; top: 688px;
  transform: translateX(-50%) rotate({tilt});
  width: 1620px; height: 2145px; z-index: 15;
}}
.ipad-shell {{
  width: 100%; height: 100%; border-radius: 68px; padding: 24px;
  background: linear-gradient(145deg, #4b5650 0%, #202723 32%, #131815 72%, #353f39 100%);
  box-shadow:
    inset 0 2px 3px rgba(255, 255, 255, 0.25),
    inset 0 -2px 4px rgba(0, 0, 0, 0.8),
    0 55px 125px rgba(0, 0, 0, 0.65);
}}
.ipad-screen-wrap {{
  width: 100%; height: 100%; border-radius: 46px; overflow: hidden;
  background: #0d100e; box-shadow: inset 0 0 0 2px rgba(0,0,0,0.85);
}}
.ipad-screen {{ width: 100%; height: 100%; object-fit: cover; object-position: top center; display: block; }}
"""
    return f"""<!doctype html><html><head><meta charset="utf-8"><style>{BASE_CSS}{extra_css}</style></head>
<body><div class="canvas">
  {ocean_bg_svg(w, h, uid, "portrait")}
  {iphone_header_html(eyebrow, line1, line2, subtitle, uid)}
  <div class="ipad-stage"><div class="ipad-shell"><div class="ipad-screen-wrap">
    <img class="ipad-screen" src="{shot_uri}" alt="Ephyrio iPad"/>
  </div></div></div>
  {grain_svg(w, h)}
</div></body></html>"""


def render_landscape_html(family: str, locale: str, idx: int, spec: tuple[str, str, str, str], mac_dir: Path) -> str:
    eyebrow, line1, line2, subtitle = spec
    cap_loc = CAPTURE_LOCALE[locale]
    uid = f"{family.lower()}-{locale}-{idx}"
    if family == "Mac":
        w, h = 1280, 800
        files = ["01-home.png", "06-equalizer.png", "02-albums.png", "03-search.png", "05-queue.png"]
        shot_uri = b64_uri(mac_dir / cap_loc / files[idx])
        pad_top, pad_x = 34, 72
        eb_size, hl_size, sub_size = 18, 42, 20
        jelly_w, jelly_h, jelly_top, jelly_right = 114, 102, 28, 70
        frame_top, frame_w, frame_h, frame_rad, frame_pad = 196, 900, 562, 20, 8
    else:
        w, h = 1920, 1080
        files = ["04-player.png", "06-equalizer.png", "01-home.png", "05-queue.png"]
        shot_uri = b64_uri(CAPTURES / "TV" / cap_loc / files[idx])
        pad_top, pad_x = 50, 110
        eb_size, hl_size, sub_size = 24, 62, 28
        jelly_w, jelly_h, jelly_top, jelly_right = 166, 148, 42, 104
        frame_top, frame_w, frame_h, frame_rad, frame_pad = 254, 1420, 799, 26, 10

    extra_css = f"""
html, body, .canvas {{ width: {w}px; height: {h}px; }}
.header {{
  position: relative; z-index: 10;
  padding: {pad_top}px {pad_x}px 0;
  display: flex; flex-direction: column; align-items: flex-start;
}}
.eyebrow-row {{ display: flex; align-items: center; gap: 12px; margin-bottom: 10px; }}
.eyebrow-line {{ width: 32px; height: 3.5px; border-radius: 2px; background: #e9c46a; }}
.eyebrow {{
  font-family: "SF Pro Rounded", -apple-system, sans-serif;
  font-size: {eb_size}px; font-weight: 700; color: #e9c46a;
}}
.headline {{
  font-family: "SF Pro Rounded", "SF Pro Display", -apple-system, sans-serif;
  font-size: {hl_size}px; font-weight: 800; line-height: 1.08; letter-spacing: -0.028em;
  color: #f4f1e8; max-width: {w - pad_x * 2 - jelly_w - 40}px;
}}
.headline .mint {{ color: #5ce5a3; }}
.subtitle {{
  margin-top: 8px; font-size: {sub_size}px; font-weight: 450; line-height: 1.3;
  color: #a9bfb3; max-width: {w - pad_x * 2 - jelly_w - 40}px;
}}
.mascot-float {{
  position: absolute; top: {jelly_top}px; right: {jelly_right}px;
  width: {jelly_w}px; height: {jelly_h}px;
  z-index: 20; transform: rotate(-8deg);
  filter: drop-shadow(0 14px 22px rgba(0, 0, 0, 0.36));
}}
.mascot {{ width: 100%; height: 100%; }}
.stage {{
  position: absolute; left: 50%; top: {frame_top}px;
  transform: translateX(-50%);
  width: {frame_w}px; height: {frame_h}px;
  z-index: 15;
  border-radius: {frame_rad}px;
  padding: {frame_pad}px;
  background: linear-gradient(145deg, #4b5650 0%, #202723 34%, #131815 74%, #353f39 100%);
  box-shadow:
    inset 0 1.5px 2px rgba(255, 255, 255, 0.24),
    0 34px 80px rgba(0, 0, 0, 0.62);
}}
.stage img {{
  width: 100%; height: 100%;
  border-radius: {frame_rad - 6}px;
  display: block; object-fit: cover;
}}
"""
    return f"""<!doctype html><html><head><meta charset="utf-8"><style>{BASE_CSS}{extra_css}</style></head>
<body><div class="canvas">
  {ocean_bg_svg(w, h, uid, "landscape")}
  <div class="header">
    <div class="eyebrow-row"><span class="eyebrow-line"></span><span class="eyebrow">{html.escape(eyebrow)}</span></div>
    <h1 class="headline">{html.escape(line1)}<span class="mint">{html.escape(line2)}</span></h1>
    <p class="subtitle">{html.escape(subtitle)}</p>
  </div>
  <div class="mascot-float">{jelly_svg("mascot", uid)}</div>
  <div class="stage"><img src="{shot_uri}" alt="Ephyrio {family}"/></div>
  {grain_svg(w, h)}
</div></body></html>"""


def render_watch_html(locale: str, idx: int, spec: tuple[str, str, str, str]) -> str:
    w, h = 416, 496
    eyebrow, line1, line2, _ = spec
    cap_loc = CAPTURE_LOCALE[locale]
    files = ["01-nowPlaying.png", "02-queue.png", "03-browse.png"]
    shot_uri = b64_uri(CAPTURES / "Watch" / cap_loc / files[idx])
    uid = f"watch-{locale}-{idx}"
    tilt = "-1.2deg" if idx % 2 == 0 else "1.2deg"

    max_len = max(len(line1), len(line2))
    if len(line1) >= 13 or max_len >= 15:
        hl_size = 24
    elif max_len >= 13:
        hl_size = 26
    else:
        hl_size = 28

    extra_css = f"""
html, body, .canvas {{ width: {w}px; height: {h}px; }}
.header {{
  position: relative; z-index: 10;
  padding: 24px 24px 0;
  display: flex; flex-direction: column; align-items: flex-start;
}}
.eyebrow-row {{ display: flex; align-items: center; gap: 8px; margin-bottom: 6px; }}
.eyebrow-line {{ width: 18px; height: 2.5px; border-radius: 2px; background: #e9c46a; }}
.eyebrow {{
  font-family: "SF Pro Rounded", -apple-system, sans-serif;
  font-size: 13px; font-weight: 700; color: #e9c46a;
}}
.headline {{
  font-family: "SF Pro Rounded", "SF Pro Display", -apple-system, sans-serif;
  font-size: {hl_size}px; font-weight: 800; line-height: 1.07; letter-spacing: -0.025em;
  color: #f4f1e8; max-width: 286px;
}}
.hl-line {{ white-space: nowrap; }}
.headline .mint {{ color: #5ce5a3; }}
.mascot-float {{
  position: absolute; top: 20px; right: 18px;
  width: 68px; height: 60px; z-index: 20;
  transform: rotate(-8deg);
  filter: drop-shadow(0 8px 14px rgba(0, 0, 0, 0.36));
}}
.mascot {{ width: 100%; height: 100%; }}
.watch-stage {{
  position: absolute; left: 50%; top: 124px;
  transform: translateX(-50%) rotate({tilt});
  width: 292px; height: 348px; z-index: 15;
}}
.watch-shell {{
  position: relative; width: 100%; height: 100%;
  border-radius: 64px; padding: 14px;
  background: linear-gradient(145deg, #525e57 0%, #232a26 32%, #131815 72%, #39443e 100%);
  box-shadow:
    inset 0 1.5px 2px rgba(255, 255, 255, 0.26),
    inset 0 -1.5px 3px rgba(0, 0, 0, 0.8),
    0 24px 52px rgba(0, 0, 0, 0.62);
}}
/* Digital Crown + Side Button */
.watch-shell::before {{
  content: ""; position: absolute; right: -7px; top: 76px;
  width: 8px; height: 52px; border-radius: 3px 5px 5px 3px;
  background: linear-gradient(180deg, #5a665f 0%, #2b332e 50%, #444e48 100%);
  box-shadow: 0 1px 3px rgba(0, 0, 0, 0.55);
}}
.watch-shell::after {{
  content: ""; position: absolute; right: -4px; top: 158px;
  width: 5px; height: 66px; border-radius: 2px 4px 4px 2px;
  background: linear-gradient(180deg, #434d47, #222825);
}}
.watch-screen-wrap {{
  width: 100%; height: 100%; border-radius: 50px; overflow: hidden;
  background: #000000; box-shadow: inset 0 0 0 2px rgba(0, 0, 0, 0.9);
}}
.watch-screen {{ width: 100%; height: 100%; object-fit: cover; display: block; }}
"""
    return f"""<!doctype html><html><head><meta charset="utf-8"><style>{BASE_CSS}{extra_css}</style></head>
<body><div class="canvas">
  {ocean_bg_svg(w, h, uid, "portrait")}
  <div class="header">
    <div class="eyebrow-row"><span class="eyebrow-line"></span><span class="eyebrow">{html.escape(eyebrow)}</span></div>
    <h1 class="headline"><span class="hl-line">{html.escape(line1)}</span><br><span class="hl-line mint">{html.escape(line2)}</span></h1>
  </div>
  <div class="mascot-float">{jelly_svg("mascot", uid)}</div>
  <div class="watch-stage"><div class="watch-shell"><div class="watch-screen-wrap">
    <img class="watch-screen" src="{shot_uri}" alt="Ephyrio Apple Watch"/>
  </div></div></div>
  {grain_svg(w, h)}
</div></body></html>"""


def render_html_to_rgb_png(html_text: str, out_png: Path, width: int, height: int, scale: int = 1) -> None:
    with tempfile.TemporaryDirectory(prefix="ephyrio-mkt-") as tmp:
        tmp_p = Path(tmp)
        html_file = tmp_p / "slide.html"
        raw_png = tmp_p / "raw.png"
        html_file.write_text(html_text, encoding="utf-8")
        subprocess.run(
            [
                CHROME,
                "--headless=new",
                "--disable-gpu",
                "--no-sandbox",
                "--hide-scrollbars",
                f"--force-device-scale-factor={scale}",
                f"--window-size={width},{height}",
                f"--screenshot={raw_png}",
                html_file.as_uri(),
            ],
            check=True,
            capture_output=True,
            timeout=60,
        )
        out_png.parent.mkdir(parents=True, exist_ok=True)
        cmd = [
            "magick",
            str(raw_png),
            "-crop", f"{width * scale}x{height * scale}+0+0",
            "+repage",
        ]
        if scale > 1:
            cmd.extend(["-filter", "Lanczos", "-resize", f"{width}x{height}!"])
        cmd.extend([
            "-colorspace", "sRGB",
            "-alpha", "off",
            "-depth", "8",
            "-define", "png:color-type=2",
            str(out_png),
        ])
        subprocess.run(cmd, check=True, capture_output=True, timeout=60)
    raw = out_png.read_bytes()
    rw, rh, depth, color = struct.unpack(">IIBB", raw[16:26])
    assert (rw, rh) == (width, height) and depth == 8 and color == 2, (
        f"Bad PNG {out_png}: {rw}x{rh} d={depth} c={color}"
    )


def build(output: Path, locales: list[str], families: list[str] | None = None) -> None:
    if not Path(CHROME).exists():
        raise SystemExit(f"Missing Google Chrome: {CHROME}")
    if not shutil.which("magick"):
        raise SystemExit("Missing required tool: magick")
    output.mkdir(parents=True, exist_ok=True)
    selected = set(families or ["iPhone", "iPad", "Mac", "TV", "Watch"])

    with tempfile.TemporaryDirectory(prefix="ephyrio-mac-tiles-") as mac_tmp:
        mac_dir = prepare_mac_captures(Path(mac_tmp))
        jobs: list[tuple[str, str, Path, str, int, int, int]] = []

        for locale in locales:
            spec = SLIDES[locale]
            if "iPhone" in selected:
                for idx, row in enumerate(spec["iPhone"]):
                    rel = Path("iPhone") / locale / f"{idx + 1:02d}-marketing.png"
                    jobs.append((locale, "iPhone", output / rel, render_iphone_html(locale, idx, row, mac_dir), 1206, 2622, 1))
            if "iPad" in selected:
                for idx, row in enumerate(spec["iPad"]):
                    rel = Path("iPad") / locale / f"{idx + 1:02d}-marketing.png"
                    jobs.append((locale, "iPad", output / rel, render_ipad_html(locale, idx, row), 2064, 2752, 1))
            if "Mac" in selected:
                for idx, row in enumerate(spec["Mac"]):
                    rel = Path("Mac") / locale / f"{idx + 1:02d}-marketing.png"
                    jobs.append((locale, "Mac", output / rel, render_landscape_html("Mac", locale, idx, row, mac_dir), 1280, 800, 1))
            if "TV" in selected:
                for idx, row in enumerate(spec["TV"]):
                    rel = Path("TV") / locale / f"{idx + 1:02d}-marketing.png"
                    jobs.append((locale, "TV", output / rel, render_landscape_html("TV", locale, idx, row, mac_dir), 1920, 1080, 1))
            if "Watch" in selected:
                for idx, row in enumerate(spec["Watch"]):
                    rel = Path("Watch") / locale / f"{idx + 1:02d}-marketing.png"
                    jobs.append((locale, "Watch", output / rel, render_watch_html(locale, idx, row), 416, 496, 2))

        workers = min(4, os.cpu_count() or 4)
        with ThreadPoolExecutor(max_workers=workers) as pool:
            futures = {
                pool.submit(render_html_to_rgb_png, html_txt, out_p, w, h, sc): (loc, fam, out_p)
                for loc, fam, out_p, html_txt, w, h, sc in jobs
            }
            done = 0
            for fut in as_completed(futures):
                fut.result()
                done += 1
                if done % 25 == 0 or done == len(jobs):
                    print(f"Rendered {done}/{len(jobs)} marketing screenshots...", flush=True)

    cards = [
        (loc, fam, out_p.relative_to(output).as_posix())
        for loc, fam, out_p, _, _, _, _ in jobs
    ]
    items_html = "".join(
        f'<figure><a href="{rel}"><img src="{rel}" loading="lazy"></a><figcaption>{fam} · {loc} · {Path(rel).name}</figcaption></figure>'
        for loc, fam, rel in cards
    )
    (output / "index.html").write_text(
        "<!doctype html><meta charset='utf-8'><title>Ephyrio Marketing Screenshots</title>"
        "<style>body{font:15px -apple-system,sans-serif;background:#091410;color:#f4f1e8;margin:32px}"
        ".grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(240px,1fr));gap:20px}"
        "figure{margin:0;background:#10231b;padding:12px;border-radius:14px;border:1px solid #1f3c2f}"
        "img{width:100%;height:auto;border-radius:8px;display:block}figcaption{margin-top:8px;color:#a9bfb3;font-size:13px}</style>"
        f"<h1>Ephyrio App Store Marketing Screenshots ({len(jobs)} images)</h1><div class='grid'>{items_html}</div>",
        encoding="utf-8",
    )
    print(f"Rendered {len(jobs)} opaque RGB marketing screenshots into {output}", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "build/release-materials/marketing-screenshots")
    parser.add_argument("--locales", nargs="*", default=list(SLIDES.keys()))
    parser.add_argument("--families", nargs="*", choices=["iPhone", "iPad", "Mac", "TV", "Watch"])
    args = parser.parse_args()
    build(args.output, args.locales, args.families)
