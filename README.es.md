[English](README.md) · **Español**

<p align="center">
  <img src="docs/readme/header.png" alt="Sonoglitch: una cámara moldeada por el sonido, la luz y el movimiento" width="1024">
</p>

# Sonoglitch

[![Licencia: Apache-2.0](https://img.shields.io/badge/Licencia-Apache--2.0-6E5AA8)](LICENSE)
[![Versión](https://img.shields.io/github/v/release/dferrandizmont/sonoglitch?include_prereleases&label=versi%C3%B3n&color=6E5AA8)](https://github.com/dferrandizmont/sonoglitch/releases)
[![Descargas](https://img.shields.io/github/downloads/dferrandizmont/sonoglitch/total?label=descargas&color=6E5AA8)](https://github.com/dferrandizmont/sonoglitch/releases)
[![Ko-fi](https://img.shields.io/badge/Ko--fi-Inv%C3%ADtame_a_un_caf%C3%A9-FF5E5B?logo=kofi&logoColor=white)](https://ko-fi.com/danielmfdev)

Sonoglitch es una cámara gratuita y de código abierto que deja que el entorno
dé forma a la foto. El nivel de sonido del micrófono, la luz del entorno y el
movimiento de la escena y del móvil alimentan un fragment shader en vivo: seis
estilos convierten esas tres lecturas en roturas digitales, ruido de cinta,
resplandor de fósforo, ondas, mapas de calor o dispersión prismática. Haz una
foto, elige el recorte y la composición, y guárdala en la galería o compártela.

**Gratis · Sin anuncios · Sin cuentas · Funciona sin conexión · Código abierto**

## Descargas

<p>
  <a href="https://play.google.com/store/apps/details?id=es.sonoglitch.android"><img src="https://img.shields.io/badge/Google_Play-Disponible_en-414141?logo=googleplay&amp;style=for-the-badge" alt="Disponible en Google Play"></a>
  <a href="https://github.com/dferrandizmont/sonoglitch/releases"><img src="https://img.shields.io/badge/Disponible_en-GitHub-181717?logo=github&amp;style=for-the-badge" alt="Disponible en GitHub"></a>
</p>

Android 10 (API 29) o posterior; en Google Play y como APK en
GitHub; iOS todavía no está publicado. El comportamiento de la cámara y el
rendimiento pueden variar según el dispositivo.

<details>
<summary>Instala el APK desde GitHub</summary>

1. Abre la [página de versiones](https://github.com/dferrandizmont/sonoglitch/releases) y elige la versión más reciente.
2. Descarga `sonoglitch-<versión>.apk` y su archivo `.sha256`.
3. Comprueba el APK antes de instalarlo: `sha256sum -c sonoglitch-<versión>.apk.sha256` en Linux, `shasum -a 256 -c sonoglitch-<versión>.apk.sha256` en macOS o `Get-FileHash sonoglitch-<versión>.apk -Algorithm SHA256` en Windows, comparado con el hash del archivo `.sha256`.
4. Instálalo en el móvil, permitiendo aplicaciones de origen desconocido.
5. Comprueba la versión en **Ajustes > Acerca de**.

El APK de GitHub y la app de Play comparten una firma a partir de la 1.0.0, así que cualquiera de las
dos actualiza a la otra. Las versiones anteriores a la 1.0.0 (y la app de prueba antigua) usan el paquete antiguo (es.sonoglitch.app): instala la nueva y desinstala la antigua; solo se pierden los ajustes, tus fotos siguen en la galería.
</details>

## Capturas

<p>
  <a href="docs/readme/es/01-prism-live.png"><img src="docs/readme/es/01-prism-live.png" width="19%" alt="Visor en directo con el estilo Prism"></a>
  <a href="docs/readme/es/02-thermal-live.png"><img src="docs/readme/es/02-thermal-live.png" width="19%" alt="Visor en directo con el estilo Thermal"></a>
  <a href="docs/readme/es/03-ripple-live.png"><img src="docs/readme/es/03-ripple-live.png" width="19%" alt="Visor en directo con el estilo Ripple"></a>
  <a href="docs/readme/es/04-result-full.png"><img src="docs/readme/es/04-result-full.png" width="19%" alt="Pantalla de resultado con la composición Full"></a>
  <a href="docs/readme/es/05-result-sound-strip.png"><img src="docs/readme/es/05-result-sound-strip.png" width="19%" alt="Pantalla de resultado con la composición Sound strip"></a>
</p>

Pulsa una captura para ampliarla.

<details>
<summary>Más capturas</summary>

<p>
  <a href="docs/readme/es/06-result-poster.png"><img src="docs/readme/es/06-result-poster.png" width="19%" alt="Pantalla de resultado con la composición Poster"></a>
  <a href="docs/readme/es/07-before-after.png"><img src="docs/readme/es/07-before-after.png" width="19%" alt="Pantalla de la foto mostrando la original, sin el efecto, para compararla con la procesada"></a>
  <a href="docs/readme/es/08-landscape-result.png"><img src="docs/readme/es/08-landscape-result.png" width="19%" alt="Resultado de una foto en horizontal"></a>
</p>
</details>

## Funciones

El ruido marca la fuerza de la perturbación, la luz el tono y el contraste, y
el movimiento cuánto se mueve la imagen y las estelas que deja. Cada estilo
usa esas tres lecturas a su manera, y el efecto está acotado, así que el sujeto
sigue siendo reconocible.

- **Seis estilos.** Static, Tape, Phosphor, Ripple, Thermal y Prism.
- **Visor en directo.** El efecto ya está sobre la imagen; el botón de estilo o un deslizamiento lo cambian. El panel de estilos ofrece también **Al azar** y **Según el lugar**, que elige un estilo para el ambiente y te dice por qué.
- **Disparo auto.** La cámara hace la foto cuando el sonido supera un umbral tras un segundo de calma, o cuando la escena da un salto. En Android también puedes hacer la foto con los botones de volumen (Ajustes > Botones de volumen).
- **Tres composiciones de exportación.** Solo la foto, una banda de sonido con los valores medidos o un póster con el nombre del estilo.
- **Cuatro recortes.** La proporción original, un cuadrado 1:1 centrado, un vertical 4:5 centrado y un 9:16 para historias.
- **Tres niveles de calidad.** Estándar (hasta 2048 px en el lado largo), Alta (hasta 4096 px) y Máxima (hasta el tamaño nativo del sensor), según el tamaño del original y los límites del dispositivo.
- **PNG o JPEG.** Guardado en la galería o compartido con el menú del sistema. Mantén pulsada la foto para compararla con el original.

<details>
<summary>Más sobre los límites de calidad</summary>

El tope de 24 megapíxeles se aplica a la foto recortada: la composición Sound
strip añade su banda y el póster su marco y su pie, así que el archivo exportado
puede ser algo mayor.
</details>

## Privacidad

La app solo lee el nivel de volumen del micrófono y la energía de tres bandas
de frecuencias, en memoria: el audio nunca se graba, almacena ni transmite. El
procesamiento es local, sin cuentas, sin anuncios, sin analítica y sin
servidores.

[Política de privacidad](https://sonoglitch.mainshai.com/es/privacy/) · Web: [sonoglitch.mainshai.com](https://sonoglitch.mainshai.com/es/) · Soporte: **sonoglitch@mainshai.com**.

## Novedades

**1.1.0** (2026-12-03): linterna, zoom con pellizco y botón 1×/2×, temporizador de 3 o 10 s y una cuadrícula de
tercios opcional en la cámara; importa una foto de tu galería y dale cualquier estilo; una demo que enseña el efecto
sin pedir permisos; y un repaso completo de accesibilidad para TalkBack y VoiceOver.

**1.0.1** (2026-12-03): el botón de permisos de cámara y micrófono ya no se queda cargando en el primer
arranque, y las respuestas de soporte salen ya sin ningún seguimiento (política de privacidad del 2026-12-03).

**1.0.0** (2026-11-23): Sonoglitch pasa a una ficha nueva de Google Play y a un paquete Android nuevo
(`es.sonoglitch.android`), en una prueba abierta en la que puede entrar cualquiera. Si tienes la app de prueba antigua
o un APK anterior, instala la nueva y desinstala la antigua: las fotos siguen en la galería y solo se pierden los ajustes.

Consulta el [CHANGELOG.md](CHANGELOG.md) o las [versiones](https://github.com/dferrandizmont/sonoglitch/releases).

## Contribuir

Las incidencias, las ideas y las traducciones son bienvenidas. Cómo compilar,
probar y contribuir: [CONTRIBUTING.md](CONTRIBUTING.md).

Las versiones de GitHub incluyen un enlace opcional a
[Ko-fi](https://ko-fi.com/danielmfdev) en Ajustes; la versión de Google Play no
lo tiene, porque Play no permite donaciones fuera de su propia facturación.

## Licencia

Sonoglitch se distribuye con la licencia [Apache-2.0](LICENSE). Las
contribuciones usan la misma licencia.
