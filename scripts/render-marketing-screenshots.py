#!/usr/bin/env python3
"""Render App Store marketing screenshots with localized headlines and real native captures.

Leaves tracked raw captures under docs/design/store/captures untouched and exports opaque 8-bit RGB
PNGs sized for Apple's App Store Connect slots (iPhone 1206x2622, iPad 2064x2752, Mac 1280x800,
Apple TV 1920x1080) across all store locales.
"""
import argparse
import base64
import html
import json
import shutil
import struct
import subprocess
import textwrap
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CAPTURES = ROOT / "docs/design/store/captures"
LOGO = ROOT / "docs/design/logo/ephyrio-mark.svg"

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

SLIDES = {
    "en-US": {
        "iPhone": [
            ("FREE · JELLYFIN MUSIC", "Native Jellyfin Music Player", "Direct play FLAC, ALAC & MP3 from your own server"),
            ("OFFLINE LISTENING", "Download Music on iPhone", "Save songs, albums & playlists for flights and commutes"),
            ("CARPLAY & SIRI", "Built for CarPlay & Siri", "A–Z library browsing, playlists & hands-free voice control"),
            ("UNIVERSAL APPLE APP", "iPhone, iPad, Mac & Apple TV", "One free native app across every screen you listen on"),
            ("LIVE QUEUE & SEARCH", "Full Queue & Instant Search", "Drag to reorder, AirPlay & two-way Jellyfin sync"),
        ],
        "iPad": [
            ("FREE · JELLYFIN MUSIC", "Your Jellyfin Library on iPad", "Fast native browsing with direct play FLAC & ALAC"),
            ("NOW PLAYING", "Artwork-First Playback", "AirPlay, editable queue & seamless session resume"),
            ("OFFLINE LISTENING", "Take Your Music Offline", "Download songs, albums & playlists to your iPad"),
            ("INSTANT SEARCH", "Find Any Track in Seconds", "Search songs, albums, artists & playlists effortlessly"),
            ("LIVE QUEUE", "Shape Your Listening Queue", "Reorder, shuffle, repeat & sync favorites with Jellyfin"),
        ],
        "Mac": [
            ("FREE · NATIVE MACOS", "Native Jellyfin Player for Mac", "Sidebar workspace, Quick Connect & direct FLAC play"),
            ("FULL LIBRARY", "Browse Every Album & Artist", "Sortable track table, genres, favorites & playlists"),
            ("INSTANT SEARCH", "Search Your Entire Server", "Keyboard shortcuts & native Mac media key controls"),
            ("DRAG & DROP QUEUE", "Edit Your Queue Live", "Expandable queue inspector synced with your library"),
        ],
        "TV": [
            ("FREE · APPLE TV", "Your Jellyfin Music on Apple TV", "Full-screen artwork & controls built for Siri Remote"),
            ("BIG-SCREEN HOME", "Shelves Made for the Living Room", "Recently played, latest albums, favorites & mixes"),
            ("NOW PLAYING", "Rich Album Art & Timeline Seek", "Queue management & direct play from your server"),
        ],
    },
    "en-GB": {
        "iPhone": [
            ("FREE · JELLYFIN MUSIC", "Native Jellyfin Music Player", "Direct play FLAC, ALAC & MP3 from your own server"),
            ("OFFLINE LISTENING", "Download Music on iPhone", "Save songs, albums & playlists for flights and commutes"),
            ("CARPLAY & SIRI", "Built for CarPlay & Siri", "A–Z library browsing, playlists & hands-free voice control"),
            ("UNIVERSAL APPLE APP", "iPhone, iPad, Mac & Apple TV", "One free native app across every screen you listen on"),
            ("LIVE QUEUE & SEARCH", "Full Queue & Instant Search", "Drag to reorder, AirPlay & two-way Jellyfin sync"),
        ],
        "iPad": [
            ("FREE · JELLYFIN MUSIC", "Your Jellyfin Library on iPad", "Fast native browsing with direct play FLAC & ALAC"),
            ("NOW PLAYING", "Artwork-First Playback", "AirPlay, editable queue & seamless session resume"),
            ("OFFLINE LISTENING", "Take Your Music Offline", "Download songs, albums & playlists to your iPad"),
            ("INSTANT SEARCH", "Find Any Track in Seconds", "Search songs, albums, artists & playlists effortlessly"),
            ("LIVE QUEUE", "Shape Your Listening Queue", "Reorder, shuffle, repeat & sync favourites with Jellyfin"),
        ],
        "Mac": [
            ("FREE · NATIVE MACOS", "Native Jellyfin Player for Mac", "Sidebar workspace, Quick Connect & direct FLAC play"),
            ("FULL LIBRARY", "Browse Every Album & Artist", "Sortable track table, genres, favourites & playlists"),
            ("INSTANT SEARCH", "Search Your Entire Server", "Keyboard shortcuts & native Mac media key controls"),
            ("DRAG & DROP QUEUE", "Edit Your Queue Live", "Expandable queue inspector synced with your library"),
        ],
        "TV": [
            ("FREE · APPLE TV", "Your Jellyfin Music on Apple TV", "Full-screen artwork & controls built for Siri Remote"),
            ("BIG-SCREEN HOME", "Shelves Made for the Living Room", "Recently played, latest albums, favourites & mixes"),
            ("NOW PLAYING", "Rich Album Art & Timeline Seek", "Queue management & direct play from your server"),
        ],
    },
    "pt-BR": {
        "iPhone": [
            ("GRÁTIS · MÚSICA JELLYFIN", "Player Nativo para Jellyfin", "FLAC, ALAC e MP3 direto do seu servidor pessoal"),
            ("OUÇA OFFLINE", "Baixe Músicas no iPhone", "Salve faixas, álbuns e playlists para ouvir sem internet"),
            ("CARPLAY E SIRI", "Feito para CarPlay e Siri", "Índice A–Z, playlists e comandos de voz no carro"),
            ("APP UNIVERSAL APPLE", "iPhone, iPad, Mac e Apple TV", "Um único app nativo e gratuito em todas as telas"),
            ("FILA E BUSCA RÁPIDA", "Fila Completa e Busca Instantânea", "Reordene por arraste, AirPlay e sincronia com Jellyfin"),
        ],
        "iPad": [
            ("GRÁTIS · MÚSICA JELLYFIN", "Sua Biblioteca Jellyfin no iPad", "Navegação nativa rápida com FLAC e ALAC diretos"),
            ("REPRODUZINDO", "Foco Total na Capa e no Som", "AirPlay, fila editável e retomada de onde parou"),
            ("OUÇA OFFLINE", "Leve Sua Música Offline", "Baixe músicas, álbuns e playlists no iPad"),
            ("BUSCA RÁPIDA", "Encontre Qualquer Faixa", "Pesquise músicas, álbuns, artistas e playlists"),
            ("FILA AO VIVO", "Organize Sua Fila do Seu Jeito", "Reordene, aleatório, repetir e favoritos sincronizados"),
        ],
        "Mac": [
            ("GRÁTIS · MACOS NATIVO", "Player Nativo Jellyfin no Mac", "Barra lateral nativa, Quick Connect e FLAC direto"),
            ("BIBLIOTECA COMPLETA", "Explore Álbuns e Artistas", "Tabela ordenável, gêneros, favoritos e playlists"),
            ("BUSCA INSTANTÂNEA", "Busque em Todo o Servidor", "Atalhos de teclado e teclas de mídia do Mac"),
            ("FILA COM ARRASTE", "Edite Sua Fila ao Vivo", "Painel de fila sincronizado com seu servidor"),
        ],
        "TV": [
            ("GRÁTIS · APPLE TV", "Suas Músicas Jellyfin na TV", "Capas em tela grande feitas para o Siri Remote"),
            ("TELA GRANDE", "Estantes Feitas para a Sala", "Recentes, novos álbuns, favoritos e mixes"),
            ("REPRODUZINDO", "Capas Nítidas e Linha do Tempo", "Controle de fila e reprodução direta do servidor"),
        ],
    },
    "es-ES": {
        "iPhone": [
            ("GRATIS · MÚSICA JELLYFIN", "Reproductor Nativo Jellyfin", "Reproduce FLAC, ALAC y MP3 directo desde tu servidor"),
            ("SIN CONEXIÓN", "Descarga Música en iPhone", "Guarda canciones, álbumes y listas para viajar"),
            ("CARPLAY Y SIRI", "Hecho para CarPlay y Siri", "Índice A–Z, listas y control por voz en el coche"),
            ("APP UNIVERSAL APPLE", "iPhone, iPad, Mac y Apple TV", "Una sola app nativa y gratuita en todos tus dispositivos"),
            ("COLA Y BÚSQUEDA", "Cola Editable y Búsqueda Rápida", "Reordena arrastrando, AirPlay y sincronización Jellyfin"),
        ],
        "iPad": [
            ("GRATIS · MÚSICA JELLYFIN", "Tu Biblioteca Jellyfin en iPad", "Navegación nativa fluida con FLAC y ALAC directos"),
            ("REPRODUCIENDO", "Diseño Centrado en las Carátulas", "AirPlay, cola editable y reanudación automática"),
            ("SIN CONEXIÓN", "Lleva Tu Música Offline", "Descarga canciones, álbumes y listas en tu iPad"),
            ("BÚSQUEDA RÁPIDA", "Encuentra Cualquier Canción", "Busca canciones, álbumes, artistas y listas"),
            ("COLA EN VIVO", "Organiza Tu Cola al Instante", "Reordena, aleatorio, repetir y favoritos sincronizados"),
        ],
        "Mac": [
            ("GRATIS · MACOS NATIVO", "Reproductor Jellyfin para Mac", "Barra lateral nativa, Quick Connect y FLAC directo"),
            ("BIBLIOTECA COMPLETA", "Explora Álbumes y Artistas", "Tabla ordenable, géneros, favoritos y listas"),
            ("BÚSQUEDA INSTANTÁNEA", "Busca en Todo Tu Servidor", "Atajos de teclado y teclas multimedia del Mac"),
            ("COLA CON ARRASTRE", "Edita Tu Cola en Vivo", "Panel de cola sincronizado con tu servidor"),
        ],
        "TV": [
            ("GRATIS · APPLE TV", "Tu Música Jellyfin en Apple TV", "Carátulas en pantalla grande para Siri Remote"),
            ("PANTALLA GRANDE", "Estanterías para el Salón", "Recientes, últimos álbumes, favoritos y mezclas"),
            ("REPRODUCIENDO", "Carátulas Nítidas y Progreso", "Gestión de cola y reproducción directa del servidor"),
        ],
    },
    "es-MX": {
        "iPhone": [
            ("GRATIS · MÚSICA JELLYFIN", "Reproductor Nativo Jellyfin", "Reproduce FLAC, ALAC y MP3 directo desde tu servidor"),
            ("SIN CONEXIÓN", "Descarga Música en iPhone", "Guarda canciones, álbumes y playlists sin internet"),
            ("CARPLAY Y SIRI", "Hecho para CarPlay y Siri", "Índice A–Z, playlists y control por voz en el auto"),
            ("APP UNIVERSAL APPLE", "iPhone, iPad, Mac y Apple TV", "Una sola app nativa y gratis en todas tus pantallas"),
            ("COLA Y BÚSQUEDA", "Cola Editable y Búsqueda Rápida", "Reordena arrastrando, AirPlay y sincronía con Jellyfin"),
        ],
        "iPad": [
            ("GRATIS · MÚSICA JELLYFIN", "Tu Biblioteca Jellyfin en iPad", "Navegación nativa rápida con FLAC y ALAC directos"),
            ("REPRODUCIENDO", "Diseño Centrado en las Carátulas", "AirPlay, cola editable y reanudación automática"),
            ("SIN CONEXIÓN", "Lleva Tu Música Offline", "Descarga canciones, álbumes y playlists en tu iPad"),
            ("BÚSQUEDA RÁPIDA", "Encuentra Cualquier Canción", "Busca canciones, álbumes, artistas y playlists"),
            ("COLA EN VIVO", "Organiza Tu Cola al Instante", "Reordena, aleatorio, repetir y favoritos sincronizados"),
        ],
        "Mac": [
            ("GRATIS · MACOS NATIVO", "Reproductor Jellyfin para Mac", "Barra lateral nativa, Quick Connect y FLAC directo"),
            ("BIBLIOTECA COMPLETA", "Explora Álbumes y Artistas", "Tabla ordenable, géneros, favoritos y playlists"),
            ("BÚSQUEDA INSTANTÁNEA", "Busca en Todo Tu Servidor", "Atajos de teclado y controles multimedia del Mac"),
            ("COLA CON ARRASTRE", "Edita Tu Cola en Vivo", "Panel de cola sincronizado con tu servidor"),
        ],
        "TV": [
            ("GRATIS · APPLE TV", "Tu Música Jellyfin en Apple TV", "Carátulas en grande diseñadas para Siri Remote"),
            ("PANTALLA GRANDE", "Estanterías para Tu Sala", "Recientes, nuevos álbumes, favoritos y mezclas"),
            ("REPRODUCIENDO", "Carátulas Nítidas y Progreso", "Control de cola y reproducción directa del servidor"),
        ],
    },
    "de-DE": {
        "iPhone": [
            ("KOSTENLOS · JELLYFIN MUSIK", "Nativer Jellyfin-Musikplayer", "FLAC, ALAC & MP3 direkt vom eigenen Server"),
            ("OFFLINE HÖREN", "Musik auf dem iPhone laden", "Songs, Alben & Playlists für unterwegs speichern"),
            ("CARPLAY & SIRI", "Gemacht für CarPlay & Siri", "A–Z-Bibliothek, Playlists & Sprachsteuerung im Auto"),
            ("UNIVERSAL-APP", "iPhone, iPad, Mac & Apple TV", "Eine kostenlose native App auf allen Apple-Geräten"),
            ("WARTESCHLANGE & SUCHE", "Warteschlange & Sofortsuche", "Drag-and-drop, AirPlay & Jellyfin-Synchronisation"),
        ],
        "iPad": [
            ("KOSTENLOS · JELLYFIN MUSIK", "Deine Jellyfin-Bibliothek am iPad", "Schnelles natives Stöbern mit FLAC-Direct-Play"),
            ("WIEDERGABE", "Albumcover im Mittelpunkt", "AirPlay, Warteschlange & nahtloses Fortsetzen"),
            ("OFFLINE HÖREN", "Musik Offline mitnehmen", "Songs, Alben & Playlists aufs iPad herunterladen"),
            ("SOFORTSUCHE", "Jeden Song sofort finden", "Songs, Alben, Interpreten & Playlists durchsuchen"),
            ("LIVE-WARTESCHLANGE", "Deine Warteschlange im Griff", "Sortieren, Zufall, Wiederholen & Favoriten-Sync"),
        ],
        "Mac": [
            ("KOSTENLOS · NATIVES MACOS", "Nativer Jellyfin-Player für Mac", "Seitenleiste, Quick Connect & direktes FLAC"),
            ("VOLLE BIBLIOTHEK", "Alle Alben & Interpreten", "Sortierbare Songtabelle, Genres & Playlists"),
            ("SOFORTSUCHE", "Gesamten Server durchsuchen", "Tastaturkürzel & Mac-Medientasten inklusive"),
            ("DRAG & DROP", "Warteschlange live bearbeiten", "Erweiterbare Warteschlange synchron zum Server"),
        ],
        "TV": [
            ("KOSTENLOS · APPLE TV", "Deine Jellyfin-Musik auf Apple TV", "Große Albumcover & Steuerung für die Siri Remote"),
            ("GROSSER BILDSCHIRM", "Regale fürs Wohnzimmer", "Zuletzt gehört, neue Alben, Favoriten & Mixes"),
            ("WIEDERGABE", "Scharfe Cover & Zeitleiste", "Warteschlange & Direct Play vom eigenen Server"),
        ],
    },
    "fr-FR": {
        "iPhone": [
            ("GRATUIT · MUSIQUE JELLYFIN", "Lecteur Natif pour Jellyfin", "FLAC, ALAC et MP3 en direct depuis votre serveur"),
            ("ÉCOUTE HORS LIGNE", "Téléchargez sur iPhone", "Morceaux, albums et playlists disponibles sans réseau"),
            ("CARPLAY ET SIRI", "Pensé pour CarPlay et Siri", "Index A–Z, playlists et commande vocale en voiture"),
            ("APP UNIVERSELLE", "iPhone, iPad, Mac et Apple TV", "Une app native gratuite sur tous vos écrans Apple"),
            ("FILE ET RECHERCHE", "File Editable et Recherche Rapide", "Glisser-déposer, AirPlay et synchro Jellyfin"),
        ],
        "iPad": [
            ("GRATUIT · MUSIQUE JELLYFIN", "Votre Bibliothèque sur iPad", "Navigation native fluide avec FLAC et ALAC directs"),
            ("LECTURE EN COURS", "Pochettes au Premier Plan", "AirPlay, file modifiable et reprise automatique"),
            ("HORS LIGNE", "Emportez Votre Musique", "Téléchargez morceaux, albums et playlists sur iPad"),
            ("RECHERCHE RAPIDE", "Trouvez Chaque Morceau", "Recherchez morceaux, albums, artistes et playlists"),
            ("FILE EN DIRECT", "Composez Votre File", "Réorganisez, aléatoire, répétition et favoris"),
        ],
        "Mac": [
            ("GRATUIT · MACOS NATIF", "Lecteur Jellyfin pour Mac", "Barre latérale native, Quick Connect et FLAC direct"),
            ("BIBLIOTHÈQUE COMPLÈTE", "Parcourez Albums et Artistes", "Tableau triable, genres, favoris et playlists"),
            ("RECHERCHE INSTANTANÉE", "Cherchez sur Votre Serveur", "Raccourcis clavier et touches multimédias Mac"),
            ("GLISSER-DÉPOSER", "Modifiez Votre File en Direct", "Panneau de file synchronisé avec Jellyfin"),
        ],
        "TV": [
            ("GRATUIT · APPLE TV", "Votre Musique sur Apple TV", "Grandes pochettes conçues pour la Siri Remote"),
            ("GRAND ÉCRAN", "Pensé pour le Salon", "Écoutes récentes, derniers albums, favoris et mix"),
            ("LECTURE EN COURS", "Pochettes Nettes et Timeline", "Gestion de file et lecture directe du serveur"),
        ],
    },
    "it": {
        "iPhone": [
            ("GRATIS · MUSICA JELLYFIN", "Lettore Nativo per Jellyfin", "FLAC, ALAC e MP3 diretti dal tuo server personale"),
            ("ASCOLTO OFFLINE", "Scarica Musica su iPhone", "Salva brani, album e playlist per ascoltare offline"),
            ("CARPLAY E SIRI", "Creato per CarPlay e Siri", "Indice A–Z, playlist e controllo vocale in auto"),
            ("APP UNIVERSALE", "iPhone, iPad, Mac e Apple TV", "Un’unica app nativa gratuita su tutti i dispositivi"),
            ("CODA E RICERCA", "Coda Live e Ricerca Istantanea", "Riordina trascinando, AirPlay e sincronia Jellyfin"),
        ],
        "iPad": [
            ("GRATIS · MUSICA JELLYFIN", "La Tua Libreria su iPad", "Navigazione nativa veloce con FLAC e ALAC diretti"),
            ("IN RIPRODUZIONE", "Copertine in Primo Piano", "AirPlay, coda modificabile e ripresa immediata"),
            ("ASCOLTO OFFLINE", "Porta la Musica Offline", "Scarica brani, album e playlist sul tuo iPad"),
            ("RICERCA RAPIDA", "Trova Ogni Brano al Volo", "Cerca brani, album, artisti e playlist"),
            ("CODA LIVE", "Organizza la Tua Coda", "Riordina, casuale, ripeti e preferiti sincronizzati"),
        ],
        "Mac": [
            ("GRATIS · MACOS NATIVO", "Lettore Jellyfin per Mac", "Barra laterale nativa, Quick Connect e FLAC diretto"),
            ("LIBRERIA COMPLETA", "Esplora Album e Artisti", "Tabella ordinabile, generi, preferiti e playlist"),
            ("RICERCA ISTANTANEA", "Cerca su Tutto il Server", "Scorciatoie da tastiera e tasti multimediali Mac"),
            ("TRASCINA IN CODA", "Modifica la Coda dal Vivo", "Pannello coda sincronizzato con il tuo server"),
        ],
        "TV": [
            ("GRATIS · APPLE TV", "La Tua Musica su Apple TV", "Copertine a tutto schermo per Siri Remote"),
            ("GRANDE SCHERMO", "Pensato per il Salotto", "Recenti, ultimi album, preferiti e mix istantanei"),
            ("IN RIPRODUZIONE", "Copertine Nitide e Timeline", "Gestione coda e riproduzione diretta dal server"),
        ],
    },
    "no": {
        "iPhone": [
            ("GRATIS · JELLYFIN-MUSIKK", "Nativ Jellyfin-musikkspiller", "Spill FLAC, ALAC og MP3 direkte fra din egen server"),
            ("OFFLINE-LYTTING", "Last ned musikk på iPhone", "Lagre sanger, album og spillelister til reisen"),
            ("CARPLAY OG SIRI", "Laget for CarPlay og Siri", "A–Å-bibliotek, spillelister og stemmestyring i bilen"),
            ("UNIVERSELL APPLE-APP", "iPhone, iPad, Mac og Apple TV", "Én gratis, nativ app på alle Apple-skjermene dine"),
            ("KØ OG HURTIGSØK", "Full kø og lynraskt søk", "Dra for å endre rekkefølge, AirPlay og Jellyfin-synk"),
        ],
        "iPad": [
            ("GRATIS · JELLYFIN-MUSIKK", "Jellyfin-biblioteket ditt på iPad", "Rask nativ navigasjon med direkte FLAC og ALAC"),
            ("SPILLER NÅ", "Albumomslag i fokus", "AirPlay, redigerbar kø og sømløs gjenopptakelse"),
            ("OFFLINE-LYTTING", "Ta musikken med offline", "Last ned sanger, album og spillelister på iPad"),
            ("HURTIGSØK", "Finn hvilken som helst låt", "Søk i sanger, album, artister og spillelister"),
            ("KØKONTROLL", "Styr køen din i sanntid", "Endre rekkefølge, tilfeldig, gjenta og favoritter"),
        ],
        "Mac": [
            ("GRATIS · NATIV MACOS", "Nativ Jellyfin-spiller for Mac", "Sidepanel, Quick Connect og direkte FLAC-avspilling"),
            ("FULLT BIBLIOTEK", "Utforsk album og artister", "Sorterbar låttabell, sjangre, favoritter og lister"),
            ("HURTIGSØK", "Søk på hele serveren", "Hurtigtaster og medietaster på Mac inkludert"),
            ("DRA OG SLIPP", "Rediger køen direkte", "Utvidbart køpanel synkronisert med serveren"),
        ],
        "TV": [
            ("GRATIS · APPLE TV", "Jellyfin-musikken på Apple TV", "Fullskjerm-omslag laget for Siri Remote"),
            ("STORSKJERM", "Hyller laget for stua", "Nylig spilt, nye album, favoritter og mikser"),
            ("SPILLER NÅ", "Skarpe omslag og tidslinje", "Køkontroll og direkte avspilling fra serveren"),
        ],
    },
}

CARPLAY_LABELS = {
    "en-US": ("CarPlay", "Home", "Library", "Playlists", "Search", "“Hey Siri, play Nova Reyes on Ephyrio”", "A–Z Index", "Up Next Queue", "Siri Ready"),
    "en-GB": ("CarPlay", "Home", "Library", "Playlists", "Search", "“Hey Siri, play Nova Reyes on Ephyrio”", "A–Z Index", "Up Next Queue", "Siri Ready"),
    "pt-BR": ("CarPlay", "Início", "Biblioteca", "Playlists", "Busca", "“E aí Siri, toque Nova Reyes no Ephyrio”", "Índice A–Z", "Fila a Seguir", "Pronto p/ Siri"),
    "es-ES": ("CarPlay", "Inicio", "Biblioteca", "Listas", "Buscar", "“Oye Siri, pon Nova Reyes en Ephyrio”", "Índice A–Z", "A Continuación", "Listo con Siri"),
    "es-MX": ("CarPlay", "Inicio", "Biblioteca", "Playlists", "Buscar", "“Oye Siri, pon Nova Reyes en Ephyrio”", "Índice A–Z", "A Continuación", "Listo con Siri"),
    "de-DE": ("CarPlay", "Start", "Mediathek", "Playlists", "Suche", "„Hey Siri, spiel Nova Reyes auf Ephyrio“", "A–Z-Index", "Nächste Titel", "Siri-bereit"),
    "fr-FR": ("CarPlay", "Accueil", "Bibliothèque", "Playlists", "Recherche", "« Dis Siri, joue Nova Reyes sur Ephyrio »", "Index A–Z", "File d’attente", "Prêt pour Siri"),
    "it": ("CarPlay", "Home", "Libreria", "Playlist", "Cerca", "“Ehi Siri, riproduci Nova Reyes su Ephyrio”", "Indice A–Z", "In Coda", "Pronto per Siri"),
    "no": ("CarPlay", "Hjem", "Bibliotek", "Lister", "Søk", "«Hei Siri, spill Nova Reyes på Ephyrio»", "A–Å-indeks", "Neste i køen", "Klar for Siri"),
}


def b64_uri(path: Path, mime: str = "image/png") -> str:
    return f"data:{mime};base64,{base64.b64encode(path.read_bytes()).decode('ascii')}"


def wrap_tspans(text: str, x: int, max_chars: int, line_height: int) -> str:
    lines = textwrap.wrap(text, width=max_chars)
    parts = []
    for i, line in enumerate(lines):
        dy = "0" if i == 0 else str(line_height)
        parts.append(f'<tspan x="{x}" dy="{dy}">{html.escape(line)}</tspan>')
    return "".join(parts)


def render_svg_to_rgb_png(svg: str, png_path: Path, width: int, height: int) -> None:
    svg_path = png_path.with_suffix(".svg")
    svg_path.parent.mkdir(parents=True, exist_ok=True)
    svg_path.write_text(svg, encoding="utf-8")
    subprocess.run(["rsvg-convert", "-w", str(width), "-h", str(height), "-o", str(png_path), str(svg_path)], check=True)
    subprocess.run([
        "magick", str(png_path),
        "-colorspace", "sRGB", "-alpha", "off", "-depth", "8", "-define", "png:color-type=2",
        str(png_path),
    ], check=True)
    raw = png_path.read_bytes()
    rw, rh, depth, color = struct.unpack(">IIBB", raw[16:26])
    assert (rw, rh) == (width, height) and depth == 8 and color == 2, f"Bad PNG {png_path}: {rw}x{rh} d={depth} c={color}"
    svg_path.unlink(missing_ok=True)


def backdrop_defs(width: int, height: int, glow_cx: str = "50%", glow_cy: str = "18%") -> str:
    return f"""
    <defs>
      <linearGradient id="bg" x1="0" y1="0" x2="0" y2="1">
        <stop offset="0%" stop-color="#101813"/>
        <stop offset="48%" stop-color="#0d100e"/>
        <stop offset="100%" stop-color="#090c0a"/>
      </linearGradient>
      <radialGradient id="glow" cx="{glow_cx}" cy="{glow_cy}" r="60%">
        <stop offset="0%" stop-color="#2bb673" stop-opacity="0.28"/>
        <stop offset="55%" stop-color="#006437" stop-opacity="0.10"/>
        <stop offset="100%" stop-color="#0d100e" stop-opacity="0"/>
      </radialGradient>
      <filter id="shadow" x="-15%" y="-10%" width="130%" height="130%">
        <feDropShadow dx="0" dy="26" stdDeviation="30" flood-color="#000000" flood-opacity="0.65"/>
      </filter>
    </defs>
    <rect width="{width}" height="{height}" fill="url(#bg)"/>
    <rect width="{width}" height="{height}" fill="url(#glow)"/>
    """


def phone_header(badge: str, headline: str, subtitle: str, width: int = 1206) -> str:
    cx = width // 2
    badge_w = max(360, min(width - 140, len(badge) * 19 + 84))
    badge_x = cx - badge_w // 2
    title_lines = textwrap.wrap(headline, width=18)
    title_y = 228 if len(title_lines) <= 2 else 206
    title_size = 86 if len(title_lines) <= 2 else 74
    title_lh = 98 if len(title_lines) <= 2 else 84
    sub_y = title_y + len(title_lines) * title_lh + 22
    return f"""
    <rect x="{badge_x}" y="90" width="{badge_w}" height="56" rx="28" fill="#16241c" stroke="#2bb673" stroke-opacity="0.55" stroke-width="2"/>
    <text x="{cx}" y="127" text-anchor="middle" fill="#63e2a2" font-family="SF Pro Display,-apple-system,Helvetica Neue,sans-serif" font-size="25" font-weight="700" letter-spacing="2.2">{html.escape(badge)}</text>
    <text x="{cx}" y="{title_y}" text-anchor="middle" fill="#f3f5f3" font-family="SF Pro Display,-apple-system,Helvetica Neue,sans-serif" font-size="{title_size}" font-weight="800">{wrap_tspans(headline, cx, 18, title_lh)}</text>
    <text x="{cx}" y="{sub_y}" text-anchor="middle" fill="#9fb0a5" font-family="SF Pro Text,-apple-system,Helvetica Neue,sans-serif" font-size="38" font-weight="500">{wrap_tspans(subtitle, cx, 36, 48)}</text>
    """


def framed_phone(img_uri: str, x: int, y: int, w: int, h: int, clip_id: str = "phoneClip") -> str:
    pad = 16
    ix, iy, iw, ih = x + pad, y + pad, w - pad * 2, h - pad * 2
    r_outer = 92
    r_inner = 78
    return f"""
    <defs>
      <clipPath id="{clip_id}">
        <rect x="{ix}" y="{iy}" width="{iw}" height="{ih}" rx="{r_inner}" ry="{r_inner}"/>
      </clipPath>
    </defs>
    <g filter="url(#shadow)">
      <rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r_outer}" ry="{r_outer}" fill="#1b211e" stroke="#39463e" stroke-width="4"/>
      <rect x="{ix}" y="{iy}" width="{iw}" height="{ih}" rx="{r_inner}" ry="{r_inner}" fill="#0d100e"/>
      <image href="{img_uri}" x="{ix}" y="{iy}" width="{iw}" height="{ih}" preserveAspectRatio="xMidYMin slice" clip-path="url(#{clip_id})"/>
    </g>
    """


def render_iphone_slide(locale: str, idx: int, badge: str, headline: str, subtitle: str, out_path: Path) -> None:
    w, h = 1206, 2622
    cap_loc = CAPTURE_LOCALE[locale]
    iphone_dir = CAPTURES / "iPhone" / cap_loc
    mac_dir = CAPTURES / "Mac" / cap_loc
    tv_dir = CAPTURES / "TV" / cap_loc
    logo_uri = b64_uri(LOGO, "image/svg+xml")

    if idx == 0:
        # Slide 1: Hero Now Playing (rich single cover, no repeated album art)
        shot = b64_uri(iphone_dir / "03-player.png")
        body = framed_phone(shot, 108, 560, 990, 2120, "s1")
    elif idx == 1:
        # Slide 2: Offline Downloads on iPhone
        shot = b64_uri(iphone_dir / "05-downloads.png")
        body = framed_phone(shot, 108, 560, 990, 2120, "s2")
    elif idx == 2:
        # Slide 3: CarPlay dashboard + Siri voice card + real iPhone Home below
        cp_title, t_home, t_lib, t_pl, t_search, siri_quote, p_az, p_queue, p_siri = CARPLAY_LABELS[locale]
        cover_shot = b64_uri(iphone_dir / "03-player.png")
        home_shot = b64_uri(iphone_dir / "01-home.png")
        body = f"""
        <defs>
          <clipPath id="cpCoverClip"><rect x="150" y="695" width="330" height="330" rx="28"/></clipPath>
          <clipPath id="s3Phone"><rect x="164" y="1396" width="878" height="1260" rx="68"/></clipPath>
        </defs>
        <!-- CarPlay Head-Unit Display Card -->
        <g filter="url(#shadow)">
          <rect x="74" y="555" width="1058" height="585" rx="44" fill="#131815" stroke="#36453c" stroke-width="4"/>
          <!-- CarPlay top bar -->
          <rect x="104" y="585" width="998" height="74" rx="24" fill="#1b221e"/>
          <image href="{logo_uri}" x="126" y="598" width="48" height="48"/>
          <text x="190" y="632" fill="#f3f5f3" font-family="SF Pro Display,-apple-system,sans-serif" font-size="27" font-weight="700">{html.escape(cp_title)}</text>
          <rect x="355" y="599" width="142" height="46" rx="23" fill="#2bb673"/>
          <text x="426" y="630" text-anchor="middle" fill="#0b120e" font-family="SF Pro Text,-apple-system,sans-serif" font-size="23" font-weight="700">{html.escape(t_home)}</text>
          <text x="580" y="630" text-anchor="middle" fill="#b7c5bc" font-family="SF Pro Text,-apple-system,sans-serif" font-size="23" font-weight="600">{html.escape(t_lib)}</text>
          <text x="745" y="630" text-anchor="middle" fill="#b7c5bc" font-family="SF Pro Text,-apple-system,sans-serif" font-size="23" font-weight="600">{html.escape(t_pl)}</text>
          <text x="920" y="630" text-anchor="middle" fill="#b7c5bc" font-family="SF Pro Text,-apple-system,sans-serif" font-size="23" font-weight="600">{html.escape(t_search)}</text>
          <!-- Real cropped artwork from Now Playing (shifted to crop purely inside the square cover) -->
          <image href="{cover_shot}" x="112" y="538" width="406" height="884" preserveAspectRatio="xMidYMin slice" clip-path="url(#cpCoverClip)"/>
          <!-- Track info & CarPlay controls -->
          <text x="520" y="772" fill="#f3f5f3" font-family="SF Pro Display,-apple-system,sans-serif" font-size="48" font-weight="800">Low Tide</text>
          <text x="520" y="824" fill="#9fb0a5" font-family="SF Pro Text,-apple-system,sans-serif" font-size="32" font-weight="500">Nova Reyes · Glass Tides</text>
          <!-- Progress bar -->
          <rect x="520" y="875" width="540" height="10" rx="5" fill="#29332d"/>
          <rect x="520" y="875" width="235" height="10" rx="5" fill="#2bb673"/>
          <!-- Transport buttons -->
          <circle cx="660" cy="968" r="34" fill="#1e2722"/>
          <polygon points="670,954 646,968 670,982" fill="#f3f5f3"/>
          <circle cx="788" cy="968" r="46" fill="#2bb673"/>
          <rect x="774" y="950" width="10" height="36" rx="3" fill="#0b120e"/>
          <rect x="792" y="950" width="10" height="36" rx="3" fill="#0b120e"/>
          <circle cx="916" cy="968" r="34" fill="#1e2722"/>
          <polygon points="906,954 930,968 906,982" fill="#f3f5f3"/>
          <!-- Bottom CarPlay feature pills -->
          <rect x="150" y="1055" width="220" height="46" rx="23" fill="#1c2720" stroke="#2bb673" stroke-opacity="0.45"/>
          <text x="260" y="1086" text-anchor="middle" fill="#63e2a2" font-family="SF Pro Text,-apple-system,sans-serif" font-size="22" font-weight="700">{html.escape(p_az)}</text>
          <rect x="392" y="1055" width="248" height="46" rx="23" fill="#1c2720" stroke="#2bb673" stroke-opacity="0.45"/>
          <text x="516" y="1086" text-anchor="middle" fill="#63e2a2" font-family="SF Pro Text,-apple-system,sans-serif" font-size="22" font-weight="700">{html.escape(p_queue)}</text>
          <rect x="662" y="1055" width="230" height="46" rx="23" fill="#1c2720" stroke="#e9c46a" stroke-opacity="0.55"/>
          <text x="777" y="1086" text-anchor="middle" fill="#e9c46a" font-family="SF Pro Text,-apple-system,sans-serif" font-size="22" font-weight="700">{html.escape(p_siri)}</text>
        </g>

        <!-- Siri voice pill -->
        <g filter="url(#shadow)">
          <rect x="94" y="1186" width="1018" height="124" rx="34" fill="#151d18" stroke="#2bb673" stroke-opacity="0.5" stroke-width="2.5"/>
          <circle cx="164" cy="1248" r="30" fill="#2bb673" fill-opacity="0.22" stroke="#2bb673" stroke-width="3"/>
          <circle cx="164" cy="1248" r="12" fill="#63e2a2"/>
          <text x="220" y="1259" fill="#eef4f0" font-family="SF Pro Display,-apple-system,sans-serif" font-size="33" font-weight="600">{html.escape(siri_quote)}</text>
        </g>

        <!-- Real iPhone companion below -->
        <g filter="url(#shadow)">
          <rect x="148" y="1380" width="910" height="1300" rx="82" fill="#1b211e" stroke="#39463e" stroke-width="4"/>
          <image href="{home_shot}" x="164" y="1396" width="878" height="1908" preserveAspectRatio="xMidYMin slice" clip-path="url(#s3Phone)"/>
        </g>
        """
    elif idx == 3:
        # Slide 4: Universal Apple Ecosystem (real Mac Albums + real Apple TV Now Playing + real iPhone Now Playing)
        mac_shot = b64_uri(mac_dir / "02-albums.png")
        tv_shot = b64_uri(tv_dir / "04-player.png")
        phone_shot = b64_uri(iphone_dir / "03-player.png")
        body = f"""
        <defs>
          <clipPath id="macClip"><rect x="74" y="575" width="1058" height="661" rx="28"/></clipPath>
          <clipPath id="tvClip"><rect x="74" y="1310" width="1058" height="595" rx="28"/></clipPath>
          <clipPath id="miniPhoneClip"><rect x="706" y="1684" width="400" height="868" rx="48"/></clipPath>
        </defs>
        <!-- Mac real capture -->
        <g filter="url(#shadow)">
          <rect x="66" y="567" width="1074" height="677" rx="34" fill="#1b211e" stroke="#3d4b42" stroke-width="3"/>
          <image href="{mac_shot}" x="74" y="575" width="1058" height="661" clip-path="url(#macClip)"/>
          <rect x="920" y="1080" width="180" height="44" rx="22" fill="#0d100e" fill-opacity="0.90" stroke="#2bb673" stroke-opacity="0.6"/>
          <text x="1010" y="1110" text-anchor="middle" fill="#63e2a2" font-family="SF Pro Text,-apple-system,sans-serif" font-size="24" font-weight="700">macOS</text>
        </g>
        <!-- Apple TV real capture -->
        <g filter="url(#shadow)">
          <rect x="66" y="1302" width="1074" height="611" rx="34" fill="#1b211e" stroke="#3d4b42" stroke-width="3"/>
          <image href="{tv_shot}" x="74" y="1310" width="1058" height="595" clip-path="url(#tvClip)"/>
          <rect x="102" y="1834" width="210" height="44" rx="22" fill="#0d100e" fill-opacity="0.86" stroke="#2bb673" stroke-opacity="0.6"/>
          <text x="207" y="1864" text-anchor="middle" fill="#63e2a2" font-family="SF Pro Text,-apple-system,sans-serif" font-size="24" font-weight="700">Apple TV</text>
        </g>
        <!-- Overlapping iPhone capture + ecosystem badges on left -->
        <g>
          <rect x="74" y="1988" width="560" height="114" rx="30" fill="#141c17" stroke="#2b3830" stroke-width="2"/>
          <text x="114" y="2036" fill="#63e2a2" font-family="SF Pro Display,-apple-system,sans-serif" font-size="30" font-weight="800">iPhone &amp; iPad</text>
          <text x="114" y="2076" fill="#a7b7ad" font-family="SF Pro Text,-apple-system,sans-serif" font-size="24">Offline · CarPlay · Siri · AirPlay</text>

          <rect x="74" y="2132" width="560" height="114" rx="30" fill="#141c17" stroke="#2b3830" stroke-width="2"/>
          <text x="114" y="2180" fill="#63e2a2" font-family="SF Pro Display,-apple-system,sans-serif" font-size="30" font-weight="800">Mac</text>
          <text x="114" y="2220" fill="#a7b7ad" font-family="SF Pro Text,-apple-system,sans-serif" font-size="24">Track Table · Drag &amp; Drop · Shortcuts</text>

          <rect x="74" y="2276" width="560" height="114" rx="30" fill="#141c17" stroke="#2b3830" stroke-width="2"/>
          <text x="114" y="2324" fill="#63e2a2" font-family="SF Pro Display,-apple-system,sans-serif" font-size="30" font-weight="800">Apple TV</text>
          <text x="114" y="2364" fill="#a7b7ad" font-family="SF Pro Text,-apple-system,sans-serif" font-size="24">Siri Remote · Big-Screen Artwork</text>
        </g>
        <g filter="url(#shadow)">
          <rect x="694" y="1672" width="424" height="892" rx="58" fill="#1b211e" stroke="#44554b" stroke-width="4"/>
          <image href="{phone_shot}" x="706" y="1684" width="400" height="868" clip-path="url(#miniPhoneClip)"/>
        </g>
        """
    else:
        # Slide 5: Queue + Search
        queue_shot = b64_uri(iphone_dir / "04-queue.png")
        search_shot = b64_uri(iphone_dir / "02-search.png")
        body = (
            framed_phone(search_shot, 48, 680, 680, 1480, "s5a")
            + framed_phone(queue_shot, 420, 560, 740, 1610, "s5b")
        )

    svg = f"""<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">
    {backdrop_defs(w, h)}
    {phone_header(badge, headline, subtitle, w)}
    {body}
    </svg>"""
    render_svg_to_rgb_png(svg, out_path, w, h)


def render_ipad_slide(locale: str, idx: int, badge: str, headline: str, subtitle: str, out_path: Path) -> None:
    w, h = 2064, 2752
    cap_loc = CAPTURE_LOCALE[locale]
    files = ["01-home.png", "03-player.png", "05-downloads.png", "02-search.png", "04-queue.png"]
    shot = b64_uri(CAPTURES / "iPad" / cap_loc / files[idx])
    cx = w // 2
    badge_w = max(460, len(badge) * 23 + 100)
    svg = f"""<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">
    {backdrop_defs(w, h)}
    <rect x="{cx - badge_w // 2}" y="92" width="{badge_w}" height="64" rx="32" fill="#16241c" stroke="#2bb673" stroke-opacity="0.55" stroke-width="2.5"/>
    <text x="{cx}" y="134" text-anchor="middle" fill="#63e2a2" font-family="SF Pro Display,-apple-system,sans-serif" font-size="30" font-weight="700" letter-spacing="2.4">{html.escape(badge)}</text>
    <text x="{cx}" y="256" text-anchor="middle" fill="#f3f5f3" font-family="SF Pro Display,-apple-system,sans-serif" font-size="102" font-weight="800">{html.escape(headline)}</text>
    <text x="{cx}" y="336" text-anchor="middle" fill="#9fb0a5" font-family="SF Pro Text,-apple-system,sans-serif" font-size="44" font-weight="500">{html.escape(subtitle)}</text>
    <defs><clipPath id="ipadClip"><rect x="192" y="454" width="1680" height="2240" rx="54"/></clipPath></defs>
    <g filter="url(#shadow)">
      <rect x="170" y="432" width="1724" height="2284" rx="68" fill="#1b211e" stroke="#3c4a41" stroke-width="5"/>
      <image href="{shot}" x="192" y="454" width="1680" height="2240" clip-path="url(#ipadClip)"/>
    </g>
    </svg>"""
    render_svg_to_rgb_png(svg, out_path, w, h)


def render_landscape_slide(family: str, locale: str, idx: int, badge: str, headline: str, subtitle: str, out_path: Path) -> None:
    cap_loc = CAPTURE_LOCALE[locale]
    if family == "Mac":
        w, h = 1280, 800
        files = ["01-home.png", "02-albums.png", "03-search.png", "05-queue.png"]
        shot = b64_uri(CAPTURES / "Mac" / cap_loc / files[idx])
        img_x, img_y, img_w, img_h = 176, 186, 928, 580
        title_size, sub_size, badge_size = 44, 21, 14
        badge_y, title_y, sub_y = 26, 108, 146
    else:
        w, h = 1920, 1080
        files = ["04-player.png", "01-home.png", "05-queue.png"]
        shot = b64_uri(CAPTURES / "TV" / cap_loc / files[idx])
        img_x, img_y, img_w, img_h = 170, 268, 1580, 888
        title_size, sub_size, badge_size = 66, 30, 20
        badge_y, title_y, sub_y = 44, 160, 214

    cx = w // 2
    badge_h = int(badge_size * 2.3)
    badge_w = max(240, int(len(badge) * badge_size * 0.78) + 64)
    svg = f"""<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">
    {backdrop_defs(w, h, glow_cy="12%")}
    <rect x="{cx - badge_w // 2}" y="{badge_y}" width="{badge_w}" height="{badge_h}" rx="{badge_h // 2}" fill="#16241c" stroke="#2bb673" stroke-opacity="0.55" stroke-width="2"/>
    <text x="{cx}" y="{badge_y + int(badge_h * 0.68)}" text-anchor="middle" fill="#63e2a2" font-family="SF Pro Display,-apple-system,sans-serif" font-size="{badge_size}" font-weight="700" letter-spacing="1.8">{html.escape(badge)}</text>
    <text x="{cx}" y="{title_y}" text-anchor="middle" fill="#f3f5f3" font-family="SF Pro Display,-apple-system,sans-serif" font-size="{title_size}" font-weight="800">{html.escape(headline)}</text>
    <text x="{cx}" y="{sub_y}" text-anchor="middle" fill="#9fb0a5" font-family="SF Pro Text,-apple-system,sans-serif" font-size="{sub_size}" font-weight="500">{html.escape(subtitle)}</text>
    <defs><clipPath id="landClip"><rect x="{img_x}" y="{img_y}" width="{img_w}" height="{img_h}" rx="20"/></clipPath></defs>
    <g filter="url(#shadow)">
      <rect x="{img_x - 8}" y="{img_y - 8}" width="{img_w + 16}" height="{img_h + 16}" rx="26" fill="#1b211e" stroke="#3c4a41" stroke-width="3"/>
      <image href="{shot}" x="{img_x}" y="{img_y}" width="{img_w}" height="{img_h}" clip-path="url(#landClip)"/>
    </g>
    </svg>"""
    render_svg_to_rgb_png(svg, out_path, w, h)


def build(output: Path, locales: list[str]) -> None:
    for tool in ("rsvg-convert", "magick"):
        if not shutil.which(tool):
            raise SystemExit(f"Missing required tool: {tool}")
    output.mkdir(parents=True, exist_ok=True)
    cards = []
    total = 0

    for locale in locales:
        spec = SLIDES[locale]
        for idx, (badge, headline, subtitle) in enumerate(spec["iPhone"]):
            rel = Path("iPhone") / locale / f"{idx + 1:02d}-marketing.png"
            render_iphone_slide(locale, idx, badge, headline, subtitle, output / rel)
            cards.append((locale, "iPhone", rel.as_posix()))
            total += 1
        for idx, (badge, headline, subtitle) in enumerate(spec["iPad"]):
            rel = Path("iPad") / locale / f"{idx + 1:02d}-marketing.png"
            render_ipad_slide(locale, idx, badge, headline, subtitle, output / rel)
            cards.append((locale, "iPad", rel.as_posix()))
            total += 1
        for idx, (badge, headline, subtitle) in enumerate(spec["Mac"]):
            rel = Path("Mac") / locale / f"{idx + 1:02d}-marketing.png"
            render_landscape_slide("Mac", locale, idx, badge, headline, subtitle, output / rel)
            cards.append((locale, "Mac", rel.as_posix()))
            total += 1
        for idx, (badge, headline, subtitle) in enumerate(spec["TV"]):
            rel = Path("TV") / locale / f"{idx + 1:02d}-marketing.png"
            render_landscape_slide("TV", locale, idx, badge, headline, subtitle, output / rel)
            cards.append((locale, "TV", rel.as_posix()))
            total += 1

    items_html = "".join(
        f'<figure><a href="{rel}"><img src="{rel}" loading="lazy"></a><figcaption>{fam} · {loc} · {Path(rel).name}</figcaption></figure>'
        for loc, fam, rel in cards
    )
    (output / "index.html").write_text(
        "<!doctype html><meta charset='utf-8'><title>Ephyrio Marketing Screenshots</title>"
        "<style>body{font:15px -apple-system,sans-serif;background:#0d100e;color:#f3f5f3;margin:32px}"
        ".grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(240px,1fr));gap:20px}"
        "figure{margin:0;background:#141815;padding:12px;border-radius:12px;border:1px solid #28302b}"
        "img{width:100%;height:auto;border-radius:8px;display:block}figcaption{margin-top:8px;color:#8f9a93;font-size:13px}</style>"
        f"<h1>Ephyrio App Store Marketing Screenshots ({total} images)</h1><div class='grid'>{items_html}</div>",
        encoding="utf-8",
    )
    print(f"Rendered {total} opaque RGB marketing screenshots into {output}", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "build/release-materials/marketing-screenshots")
    parser.add_argument("--locales", nargs="*", default=list(SLIDES.keys()))
    args = parser.parse_args()
    build(args.output, args.locales)
