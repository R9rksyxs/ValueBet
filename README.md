# ValueBet

App de macOS que busca cuotas de valor en fútbol (5 grandes ligas y Champions) comparando un modelo Poisson (Dixon-Coles) con las cuotas de bet365.es y winamax.es. Uso personal.

## Claves (gratis)
- Cuotas: https://oddspapi.io (250 peticiones al mes; cada actualización usa 5)
- Resultados: https://www.football-data.org/client/register

Se escriben en Ajustes y se guardan en el llavero. No las subas al repositorio.

## Compilar
GitHub Actions genera el `.dmg` en cada push a `main` y lo publica en Releases.
En local: `./scripts/build_dmg.sh` (requiere Xcode).

## Límites
- No usa datos de Opta ni xG: solo goles de partidos terminados.
- No tiene en cuenta lesiones ni alineaciones.
- Un valor positivo es una estimación; no garantiza ganancias.
