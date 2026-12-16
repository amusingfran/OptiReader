# Notas, resaltados y pines

## Anotar la página

1. Selecciona texto y elige **Anotar ▸ Resaltar** (⇧⌘H), **Subrayar** (⇧⌘U) o **Tachar** (⇧⌘X). La anotación se hace al instante.
2. Sin texto seleccionado, el mismo comando arma la herramienta para la siguiente selección (elígelo otra vez para desarmarla). **Anotar ▸ Paleta de anotaciones…** (⇧⌘A, o el lápiz de la barra de herramientas) permite elegir Resaltar, Subrayar, Tachar o Nota; cada texto que selecciones se anotará entonces automáticamente. **Solo leer** lo detiene.
3. **Nota** (⇧⌘N) arma la herramienta de nota: haz clic donde quieras la nota adhesiva y escribe en el cuadro que se abre.

La paleta también fija el color, el brillo y la opacidad de cada herramienta, y guarda tus colores favoritos y recientes (clic derecho en una muestra para añadirla o quitarla de favoritos).

Con el clic derecho en una anotación puedes editar su nota, aplicar el color y la opacidad actuales o eliminarla. Todo se puede deshacer con ⌘Z. Las anotaciones se guardan en la carpeta de datos de {{app}}, no dentro de tu PDF, hasta que exportes.

## El panel derecho

**Visualización ▸ Panel derecho** (⌥⌘0, último botón de la barra de herramientas) abre dos pestañas.

- **Notas**: un **Resumen** en Markdown para el libro (con **Editar** y **Listo**), seguido de una entrada por anotación en orden de página, con su cita, su color y un comentario opcional. Filtra con las fichas de color o con el campo de búsqueda.
- **Pines**: recortes pequeños de la página que quieres tener a mano. Arrastra para reordenar, haz doble clic en un título para renombrarlo y, con el clic derecho, **Insertar en notas**, **Renombrar** y **Eliminar**. Los pines insertados aparecen dentro del resumen.

Selecciona texto y elige **Citar en notas** en el menú contextual para añadirlo al resumen, con un enlace de vuelta a la página.

## Pines y recortes flotantes

- **Visualización ▸ Recorte flotante** (⇧⌘K) te deja arrastrar un rectángulo sobre la página. Se convierte en una ventana flotante pequeña que se queda encima, nítida a cualquier tamaño. Su botón **Fijar** lo guarda en la pestaña Pines.
- El botón de pin de una [vista previa de referencia](03-references.md) hace lo mismo.

## Exportar

No hay una carpeta fija para lo exportado: cada vez, {{app}} te pregunta el nombre y el lugar donde guardar el archivo. macOS suele proponer la última carpeta que usaste, así que revísala antes de pulsar **Guardar**.

- **Anotar ▸ Exportar resumen en Markdown…** y **Exportar .md…** en la pestaña Notas escriben un archivo Markdown con tu resumen, las anotaciones agrupadas por color o en orden de página, los pines y enlaces de la forma `optireader://open?path=…&page=…`. Al abrir uno de esos enlaces, {{app}} te lleva al punto exacto.
- **Anotar ▸ Exportar con anotaciones…** (⇧⌘E) guarda una copia del PDF con las anotaciones dentro («nombre (anotado).pdf»). El original nunca se toca.
