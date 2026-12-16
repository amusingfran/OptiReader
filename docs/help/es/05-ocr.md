# Libros escaneados (OCR)

Algunos PDF son solo imágenes de páginas: no se puede seleccionar, buscar ni copiar su texto. {{app}} puede reconocer el texto de esas páginas bajo demanda, en tu Mac, una página cada vez. Está apagado por defecto y nunca recorre un libro entero en segundo plano.

## Activarlo

Elige **Visualización ▸ Reconocer texto en páginas escaneadas**. Una marca indica que está activado. Solo afecta a las páginas sin capa de texto; las páginas normales no se tocan.

## Qué puedes hacer

- **Seleccionar y copiar**: arrastra un rectángulo sobre una página escaneada. Con el clic derecho tienes **Copiar texto**, **Citar en notas** o **Resaltar**. Un resaltado guarda el texto reconocido en tus notas.
- **Buscar**: con el OCR activado, una búsqueda recorre también las páginas escaneadas en segundo plano. Una pequeña cápsula al pie muestra el avance («Buscando en páginas escaneadas · 12/448») y tiene un botón para cancelar. Los resultados aparecen a medida que se reconocen las páginas.
- **Texto reajustable**: la vista reajustada usa las líneas reconocidas. Las líneas de las que el reconocedor no está seguro, como las ecuaciones, se quedan como recortes de imagen.
- **Panel de notas**: las anotaciones en páginas escaneadas muestran el texto reconocido.

## Qué esperar

- El primer reconocimiento tras instalar o actualizar {{app}} tarda cerca de un minuto mientras macOS prepara su modelo de texto. La cápsula dice «Preparando reconocimiento de texto…». Cancelar no pierde el trabajo: la página se termina y se guarda.
- Después, una página tarda bastante menos de un segundo. Las páginas reconocidas se guardan en la caché (`~/Library/Caches/OptiReader/ocr`, con un tope de 200 MB) y se reutilizan cuando vuelves a necesitarlas. Las entradas antiguas pueden borrarse al alcanzar el límite.
- El reconocimiento corre en un proceso auxiliar aparte, que arranca cuando hace falta y se cierra solo tras 30 segundos sin trabajo, así que no ocupa memoria mientras lees.
- Se reconocen inglés y español.
- Las vistas previas de referencias (ecuaciones, figuras, citas) no están disponibles en libros escaneados.
