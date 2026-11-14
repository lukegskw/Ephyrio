# Testes pendentes do proprietário

Atualizado em 14/11/2026. Este roteiro reúne as verificações ainda abertas das etapas anteriores e de P8.1.
Instale o build atual pela plataforma indicada. Relate a seção, a ação e o resultado se algo falhar.

## 1. Mac — P8.1

No Xcode, use o scheme `JellyBeat-macOS` e o destino **My Mac**.

- Abra o app normalmente: a barra lateral deve oferecer Home, Search, Albums, Artists, Tracks, Genres, Favorites e Playlists.
  Cada seleção deve mudar o título da área principal, mantendo o player na parte inferior. Confira também a animação de abertura no Mac.
- Redimensione a janela até o menor tamanho permitido e depois amplie. Recolha/reabra a barra lateral.
  Capa, título, transporte, posição, volume e botão da fila devem permanecer visíveis e utilizáveis.
- Para testar o player agora, em **Product > Scheme > Edit Scheme > Run > Arguments**, adicione `--ui-testing-mac`.
  Essa prévia usa músicas fictícias e um motor silencioso, sem acessar seu servidor. Verifique play/pause, anterior/próxima,
  shuffle/repeat, posição, volume e abrir/fechar a fila. A música/estado deve permanecer ao navegar entre as seções.
- Acrescente `--long-title` para conferir o título longo; `--minimum-window` abre a prévia diretamente no tamanho mínimo. Em outra execução, use `--empty-queue`:
  a barra deve continuar presente, mostrar que nada toca e desabilitar os comandos de reprodução.
- Remova os argumentos ao voltar ao modo normal. P8.1 entrega a estrutura; conteúdo real é P8.2, fila editável é P8.3
  e login/Settings são P8.5. As áreas de conteúdo ainda mostram um estado vazio, e a prévia não valida áudio real.

## 2. CarPlay — ajustes após os testes no carro

Use o build atual do iPhone no CarPlay.

- Selecione Search: quando o veículo permitir digitação, o teclado deve aparecer imediatamente.
- Troque rapidamente de Search para outra aba: o teclado não deve aparecer sobre a outra aba.
- Toque em um álbum e em uma playlist: a coleção completa deve começar imediatamente e abrir Now Playing.
- Ao receber uma restrição do veículo, a digitação deve ficar indisponível e os resultados já encontrados devem continuar
  acessíveis para reprodução. Faça novas buscas quando o veículo permitir.

A redução das listas enquanto o carro se move é um comportamento documentado do CarPlay; aproximadamente 13 itens
não é um limite universal do JellyBeat. P4.1–P4.9 originais e os testes de resiliência/carro real já foram aceitos.

## 3. Apple TV física — P5.1–P5.4 e P5.6

Use `JellyBeat-tvOS` no Xcode e a Apple TV física. Entre por senha ou Quick Connect.

- Percorra Home, Library, Search, Now Playing e Settings usando o Siri Remote.
- Confira as seis prateleiras da Home, as capas e o foco. Navegue por uma biblioteca longa e abra álbum, playlist e artista.
  Teste Play/Shuffle, uma música mais abaixo na coleção e o mix do artista; confira streaming e a fila completa.
- Em Now Playing, teste play/pause, anterior/próxima, shuffle/repeat, favorito e selecionar outra música da fila.
  Foque a posição: esquerda/direita deve avançar/retroceder 10 segundos; cima/baixo deve sair desse controle.
- Busque com o teclado nativo e com ditado do Siri Remote. Confira grupos de resultados, reprodução e buscas recentes.
- Segure o botão TV para abrir a Central de Controle: confira título, capa, progresso e play/pause.
- Em Settings, mude a qualidade, limpe o cache e saia da conta. Sair deve parar a reprodução e limpar a fila.

O simulador já cobre navegação/foco e os principais comandos. Ditado, áudio e Central de Controle na Apple TV real
continuam pendentes. Top Shelf é opcional e ainda não foi implementado.

## 4. iPhone — verificações visuais anteriores ainda abertas

- Home: compare **Your artists** (artistas mais ouvidos, abre o artista) e **Made for you** (outros artistas,
  inicia um mix que começa por uma música do artista escolhido). Confira se a seleção ficou menos repetitiva.
- Player: arraste Now Playing para baixo pela capa/topo; deslize o mini-player para os lados para parar a música e
  fechar o player; inicie outra música para fazê-lo reaparecer. Confira **… > Add to playlist**.
- Ícone: confira as proporções do novo ícone na tela inicial do iPhone e no Mac.

## 5. Verificações opcionais e situação geral

- No iPad, Library/Search/detalhes já foram conferidos; player, menus e Settings ainda podem receber uma revisão visual.
- Sessões de várias horas, fontes Opus/WebM e o controle de favorito em CarPlay/Watch ainda não foram validados em hardware.
- A animação de abertura do iPhone já foi aceita após duas instalações limpas sem debugger. Login, streaming,
  fila/restauração, qualidade, relatórios do servidor e resiliência de CarPlay também já foram aceitos.
- Fases 6 e 7 foram adiadas por sua solicitação. Downloads/offline, cache completo, acessibilidade, Siri/App Intents e
  demais itens dessas fases não fazem parte desta rodada. Após P8.1, o próximo passo do Mac é P8.2.
