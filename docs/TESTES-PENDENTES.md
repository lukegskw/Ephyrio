# Testes pendentes do proprietário

Atualizado em 14/11/2026. Este roteiro reúne as verificações ainda abertas das etapas anteriores e de P8.1.
Instale o build atual pela plataforma indicada. Relate a seção, a ação e o resultado se algo falhar.

## 1. Mac — P8.1 aceito; ícone atualizado

Você informou que o app está bom. A prévia silenciosa foi executada pelo agente, como solicitado: navegação pelas oito
seções mantendo música/posição, transporte, seek, volume, shuffle/repeat e abrir/fechar a fila funcionaram.
O ícone agora usa a mesma arte do iPhone, com fundo preenchido e sem a margem branca; confira-o no Dock/Finder.
Conteúdo real é P8.2, fila editável é P8.3 e login/Settings são P8.5.

## 2. CarPlay — ajustes após os testes no carro

Use o build atual do iPhone no CarPlay.

- Selecione Search: quando o veículo permitir digitação, o teclado deve aparecer imediatamente.
- Troque rapidamente de Search para outra aba: o teclado não deve aparecer sobre a outra aba.
- Em Library/Playlists, toque em álbum/playlist: deve abrir suas músicas, sem iniciar áudio. Teste Play/Shuffle e uma música mais abaixo; a fila deve preservar a coleção completa.
- Ao receber uma restrição do veículo, a digitação deve ficar indisponível e os resultados já encontrados devem continuar
  acessíveis para reprodução. Faça novas buscas quando o veículo permitir.

- Em uma lista longa, confira Previous/Next na barra superior e avance até itens além dos primeiros. Ao mudar Full/Limited,
  as páginas devem se adaptar ao novo limite e voltar à primeira página sem parar a música.

A redução das listas enquanto o carro se move é um comportamento documentado do CarPlay; aproximadamente 13 itens
não é um limite universal do JellyBeat. P4.1–P4.9 originais e os testes de resiliência/carro real já foram aceitos.

## 3. Apple TV física — P5.1–P5.4 e P5.6

Pareamento/instalação no Xcode 27.2:

1. Coloque Mac e Apple TV na mesma rede. Na TV: **Ajustes > Controles Remotos e Dispositivos > App e Dispositivos Remotos**.
2. No Xcode: **Xcode > Open Developer Tool > Device Hub > + > Pair Nearby Device… > Apple TV**.
3. Escolha a TV e informe no Mac o PIN exibido nela. O pareamento faz aparecer os ajustes de desenvolvedor; tvOS não tem a chave Developer Mode do iPhone.
4. Selecione o scheme **JellyBeat-tvOS**, sua TV física como destino, a equipe em Signing & Capabilities se solicitado, e execute **⌘R**. O projeto exige tvOS 18+.
5. Abra JellyBeat na TV e entre por senha ou Quick Connect. Para uso normal, execute sem os argumentos `--ui-testing-tv`.

Se a TV não aparecer, confira descoberta local/Bonjour e IPv6 da rede local.
Fontes: [Device Hub](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub),
[pareamento de Apple TV](https://help.apple.com/xcode/mac/current/en.lproj/devbc48d1bad.html) e
[Developer Mode/tvOS](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device).

Depois da instalação:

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

## 4. iPhone — verificações anteriores aceitas

Você confirmou que o ponto 4 está OK: diferenças das prateleiras da Home, gestos do player/mini-player,
Add to playlist e ícone. Essas verificações foram encerradas.

## 5. Verificações opcionais e situação geral

- Sessões de várias horas, fontes Opus/WebM e o controle de favorito em CarPlay/Watch ainda não foram validados em hardware.
- A animação de abertura do iPhone já foi aceita após duas instalações limpas sem debugger. Login, streaming,
  fila/restauração, qualidade, relatórios do servidor e resiliência de CarPlay também já foram aceitos.
- Fases 6 e 7 foram adiadas por sua solicitação. Downloads/offline, cache completo, acessibilidade, Siri/App Intents e
  demais itens dessas fases não fazem parte desta rodada. Após P8.1, o próximo passo do Mac é P8.2.
