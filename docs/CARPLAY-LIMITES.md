# Listas de CarPlay em movimento

Atualizado em 14/11/2026.

A restrição existe: o veículo pode limitar listas e teclado, e o CarPlay aplica essas regras.
O limite não é universalmente 13. A Apple documenta que
[`CPListTemplate.maximumItemCount`](https://developer.apple.com/documentation/carplay/cplisttemplate/maximumitemcount)
depende das restrições do veículo e deve ser consultado em execução; os eventos vêm de
[`CPSessionConfiguration`](https://developer.apple.com/documentation/carplay/cpsessionconfiguration).

Nossa resposta anterior estava incompleta. Além da restrição, havia uma falha de adaptação: Library/Playlists guardavam
o limite lido na conexão e não reagiam às mudanças. Uma página grande podia acabar cortada antes da linha Next Page.
Não coletamos um diagnóstico do veículo que prove a causa exata de cada uma das 13 entradas observadas.

A correção relê o limite, refaz as páginas quando ele muda e oferece Previous/Next também na barra superior.
Assim, a navegação não depende apenas de uma linha no final da lista. Não alteramos as restrições do sistema.
Os testes percorrem todos os artistas de uma biblioteca simulada com limite reduzido e conferem a expansão ao parar.
A confirmação no carro ainda está pendente.

## O que Apple Music e Spotify oferecem

- A [Apple orienta usar More ou Siri para opções que não aparecem em certas listas enquanto se dirige](https://support.apple.com/en-euro/guide/iphone/iphebcc8e9e6/27/ios/27).
  Isso não é uma promessa de biblioteca visual ilimitada em movimento.
- O [Spotify documenta reprodução por nome usando Siri](https://support.spotify.com/na-en/article/siri-and-spotify/):
  músicas, artistas, álbuns e playlists. Há também uma
  [resposta histórica de moderador do Spotify sobre o mesmo corte de listas](https://community.spotify.com/forum/en/discussion/4703592/while-using-carplay-it-will-only-load-the-first-10-playlists-no-more-but-other-times-it-works),
  atribuindo-o à integração do carro com CarPlay. Não inspecionamos todas as telas da versão atual do Spotify.

Para JellyBeat, a alternativa já entregue é paginação adaptativa com controles no cabeçalho, junto dos atalhos
Recentes/Favoritos da Home. Um índice A–Z e reprodução por Siri reduziriam a quantidade de navegação em bibliotecas
grandes, mas ainda não estão implementados. A busca digitada continua dependendo da permissão do veículo.
