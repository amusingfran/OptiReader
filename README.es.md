<p align="center"><img src="docs/icon.png" width="128" alt="Icono de OptiReader"></p>

<h1 align="center">OptiReader</h1>

<p align="center"><b><i>Fiat lux: que ninguna ecuación quede en la oscuridad.</i></b></p>

<p align="center">Un lector de PDF ligero y nativo para macOS, hecho para quienes leen artículos y libros de texto.<br>Un regalo para la comunidad científica: gratis, de código abierto, sin cuentas, y nada sale de tu Mac.</p>

<p align="center">
<a href="https://github.com/amusingfran/OptiReader/releases/latest"><b>⬇ Descargar para Mac</b></a> ·
<a href="docs/presentation/OptiReader-presentacion-es.pdf">Presentación (PDF)</a> ·
<a href="https://github.com/sponsors/amusingfran">♥ Donar</a> ·
<a href="README.md">English</a>
</p>

![Al apuntar a «Eq. (1.3)» aparece esa ecuación en una vista flotante](docs/screenshots/xray-es.png)

Estás en la página 400. El texto dice *«sustituyendo la Ec. (3.14) en (7.2)…»*. En casi cualquier lector retrocedes 250 páginas, miras y luego intentas encontrar dónde estabas. En OptiReader dejas el puntero sobre **Ec. (3.14)** y la ecuación viene a ti.

## Rayos X: mira a qué apunta una referencia

Deja el puntero sobre una ecuación, figura, sección o cita. OptiReader te muestra un recorte vectorial nítido sin salir de la página. **También funciona si el PDF no tiene enlaces**, porque OptiReader lee el texto y encuentra el destino por su cuenta.

| Figuras | Citas |
| --- | --- |
| ![Vista previa de una figura](docs/screenshots/xray-figure.png) | ![Vista previa de una entrada de la bibliografía](docs/screenshots/xray-citation.png) |

- Si un número de ecuación aparece en varios sitios, recorre los candidatos con **‹ ›**.
- **Ir a esa página** te lleva allí, y Retroceso te trae de vuelta.
- **Mostrar en el otro panel** la abre junto a lo que estás leyendo.
- El botón del pin la deja a mano para después.

En el libro de prueba principal del autor, un texto de óptica cuántica, 832 de sus 840 referencias a ecuaciones encuentran un destino.

## Lee dos cosas a la vez

![Un artículo y un libro lado a lado](docs/screenshots/split.png)

Divide la ventana con dos lugares del mismo libro o con dos PDF distintos. Cada panel tiene su posición, zoom, historial y marcas. También hay pestañas, ventanas separadas y un historial completo de saltos.

## Páginas que se adaptan a ti

| Una columna a la vez, en sepia | Texto reajustable, con ecuaciones nítidas |
| --- | --- |
| ![Modo lector](docs/screenshots/reader-mode.png) | ![Texto reajustado](docs/screenshots/reflow.png) |

El **modo lector** recorta los márgenes, ajusta a una columna y pasa a sepia en un solo paso. El **texto reajustable** adapta la página a la ventana y conserva ecuaciones y figuras como recortes vectoriales. Hay páginas oscuras, guía de lectura y recorte de márgenes.

![Modo oscuro con vista dividida y una vista previa](docs/screenshots/dark.png)

## Notas que siguen siendo tuyas

![Resaltados y el panel de notas](docs/screenshots/notes-es.png)

- Resalta, subraya, tacha y añade notas. Tu PDF nunca se modifica: las anotaciones viven en la carpeta de OptiReader hasta que las exportas.
- Cada libro tiene un resumen en Markdown, con tus resaltados, comentarios y pines debajo.
- Exporta a **Markdown**, con enlaces que reabren el punto exacto, o a una **copia del PDF** con las anotaciones dentro. Tú eliges la carpeta cada vez que exportas.

| Pines | Captura flotante | Paleta de anotación |
| --- | --- | --- |
| ![Panel de pines](docs/screenshots/pins.png) | ![Una figura flotando sobre la página](docs/screenshots/snapshot.png) | ![Paleta de colores](docs/screenshots/palette.png) |

## Tu biblioteca y tus libros escaneados

| Biblioteca | Reconocimiento de texto en páginas escaneadas |
| --- | --- |
| ![Biblioteca](docs/screenshots/library.png) | ![Búsqueda en un documento escaneado](docs/screenshots/ocr.png) |

La **Biblioteca** muestra tus libros recientes o una carpeta entera, con tu avance. Usa las portadas y los datos de Calibre si están. El **reconocimiento de texto** es opcional, se hace en tu Mac y va página a página, para que puedas buscar, copiar y resaltar en escaneos antiguos.

## Instalar

Necesitas **macOS 26 o posterior** en un Mac con **Apple silicon** (M1 o más nuevo).

1. Descarga `OptiReader-1.0.2.dmg` de la [última versión](https://github.com/amusingfran/OptiReader/releases/latest) y ábrelo.
2. Arrastra **OptiReader** a la carpeta **Aplicaciones** (Applications).
3. Ábrela. macOS dirá que no puede verificar la app. Pulsa **Aceptar**.
4. Ve a **Ajustes del Sistema ▸ Privacidad y seguridad**, baja y pulsa **Abrir igualmente**. Solo se hace una vez.

Los pasos 3 y 4 existen porque la app no está notarizada por Apple, algo que exige una cuenta de desarrollador de pago. Si prefieres no fiarte de una descarga, [compílala tú](docs/BUILD.md) (guía en inglés): es una orden y no hace falta Xcode.

Para comprobar la descarga, compara el resultado con el archivo `.sha256` de la versión:

```bash
shasum -a 256 ~/Downloads/OptiReader-1.0.2.dmg
```

Para que sea tu lector predeterminado, selecciona un PDF en el Finder, pulsa ⌘I, elige OptiReader en **Abrir con** y pulsa **Cambiar todo…**.

**Para desinstalar**, arrastra la app a la Papelera. Tus notas están en `~/Library/Application Support/OptiReader` y la caché en `~/Library/Caches/OptiReader`; borra también esas carpetas si no quieres dejar nada.

## Los primeros cinco minutos

1. Pulsa **⌘O** y abre un artículo, o arrástralo a la ventana. Puedes practicar con los [documentos de muestra](docs/samples).
2. Deja el puntero sobre algo como «Eq. (2)» o «[4]».
3. Haz clic para saltar allí. Pulsa **Retroceso** para volver.
4. Pulsa **C** para ajustar a una columna, y otra vez para pasar a la siguiente.
5. Selecciona una frase y pulsa **⇧⌘H** para resaltarla. Pulsa **⌥⌘0** para ver tus notas.

| Tecla | Acción | Tecla | Acción |
| --- | --- | --- | --- |
| Retroceso / ⇧Retroceso | Atrás / adelante en el historial | ⌥⌘D | Vista dividida |
| **m** + letra | Marcar esta posición | ⇧⌘O | Abrir un PDF en el otro panel |
| **'** + letra | Ir a esa marca | ⌥⌘R | Modo lector |
| **C** | Ajustar a la columna | ⇧⌘M | Recortar márgenes |
| **R** | Texto reajustable | ⇧⌘K | Captura flotante |
| **G** | Guía de lectura | ⇧⌘H | Resaltar |
| ⌘F | Buscar | ⇧⌘E | Exportar con anotaciones |

La primera vez que abres la app, te muestra un tutorial de 21 páginas; queda en **Ayuda ▸ Tutorial de OptiReader**. La guía completa está en **Ayuda ▸ Ayuda de OptiReader** y en [docs/help/es](docs/help/es/index.md). La interfaz sigue el idioma de tu Mac, en español o inglés.

## Ligero por diseño

Swift, AppKit y PDFKit, sin bibliotecas de terceros. Medido por el autor en un solo Mac durante el desarrollo:

| | |
| --- | --- |
| Descarga | 3,6 MB |
| Memoria con un libro de 1363 páginas abierto | 117–147 MB |
| Memoria con dos PDF en vista dividida | 212 MB |
| CPU mientras lees sin tocar nada | 0 % |

## Privacidad

OptiReader no tiene código de red: ni cuentas, ni analítica, ni búsqueda de actualizaciones. El reconocimiento de texto es el que trae macOS y se hace en tu Mac. Tus notas son archivos JSON y Markdown en [un formato documentado](docs/JSON-FORMATS.md).

## Límites conocidos

- No hay vistas previas de referencias en libros escaneados, ni siquiera después de reconocer su texto.
- Una referencia puede tener más de un destino posible. Por eso la vista previa ofrece candidatos, y puede equivocarse.
- El primer reconocimiento de texto tarda alrededor de un minuto, mientras macOS prepara su modelo. Los recuadros de los resultados en páginas escaneadas son aproximados.
- No hay actualizaciones automáticas. Sigue este repositorio para enterarte de las versiones nuevas.

## Contribuir

Los avisos de errores son bienvenidos en [Issues](https://github.com/amusingfran/OptiReader/issues), en español o inglés. Los más útiles indican un PDF que cualquiera pueda descargar y la referencia que falló. Para trabajar en el código, empieza por [docs/BUILD.md](docs/BUILD.md).

## Apoya OptiReader

OptiReader es gratis, con todas las funciones incluidas, y funciona igual dones o no. Si te ahorra tiempo y quieres ayudar a que crezca, puedes donar en [GitHub Sponsors](https://github.com/sponsors/amusingfran). ¡Gracias!

Compartirla con un colega o avisar de un error también ayuda.

## Licencia

[MIT](LICENSE) © 2026 amusingfran. Úsala, cámbiala, compártela, enseña con ella.

Los documentos de las capturas se escribieron para este proyecto. Están en [docs/samples](docs/samples), con la misma licencia.
