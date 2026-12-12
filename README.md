# Inventario de datos de Heroes War

Herramienta para examinar respaldos locales de Heroes War. Calcula huellas SHA-256, identifica copias, compara el contenido empaquetado de los APK Offline y mide cuántos datos faltan en las tablas históricas. El análisis lee los contenedores directamente y genera un informe JSON de metadatos.

## Empezar en Windows

Necesitas PowerShell 7 (`pwsh`), Git y los respaldos que quieras revisar. El análisis funciona sin conexión una vez que tienes el script y los archivos. Para subir cambios, usa una cuenta con permisos de escritura en GitHub.

```powershell
git clone https://github.com/daniel684434-alt/heroes_war_rebuild.git
Set-Location .\heroes_war_rebuild
```

Desde la raíz del repositorio, pasa al script las rutas de tus archivos. Sustituye las rutas del ejemplo por las de tus copias.

```powershell
$archivos = @(
    'D:\respaldos\HeroesWar_Offline_0.15.0.apk'
    'D:\respaldos\HeroesWar_Offline_0.21.0.apk'
)
.\Inventariar.ps1 -Archivos $archivos
```

El resultado se guarda en `local/inventario.json`. Usa `-Salida` para elegir otro archivo `.json`. Para repetir el análisis con la lista preparada en el equipo original, usa una ruta por línea en `local/fuentes.txt`.

```powershell
$archivos = Get-Content -LiteralPath .\local\fuentes.txt
.\Inventariar.ps1 -Archivos $archivos -Salida .\local\revision.json
```

Los archivos `.zip`, `.apk`, `.obb`, `.apks` y `.xapk` deben ser contenedores ZIP legibles. Un archivo comprimido dentro de otro contenedor cuenta como una entrada. Para analizar su interior, pásalo como archivo de entrada.

## Leer el JSON

| Campo | Qué mide |
| --- | --- |
| `esquema` | Versión de la estructura del JSON. El informe actual usa la versión `1`. |
| `contenedores_recibidos` y `contenedores_unicos` | Cantidad de rutas de entrada distintas y cantidad de huellas SHA-256 distintas. |
| `contenedores[].nombres` y `sha256` | Nombres base de las copias y huella del contenedor completo. |
| `contenedores[].entradas`, `bytes_sin_comprimir` y `formatos` | Archivos del contenedor, suma de sus tamaños declarados sin comprimir y conteo por formato. |
| `contenedores[].tablas` | Nombre, SHA-256, número de filas y valores ausentes por columna de los CSV históricos reconocidos en `data/`. |
| `comparaciones_apk_offline` | Cambios entre pares consecutivos de APK ordenados por la versión del nombre `HeroesWar_Offline_<versión>.apk`. Cada par incluye las huellas de ambos APK, los totales y el detalle por extensión. |

En las comparaciones, una entrada se identifica por su ruta interna. Una entrada en la misma ruta cuenta como modificada si cambia su SHA-256. `rutas_nuevas_con_contenido_previo` cuenta las rutas nuevas que reutilizan bytes de la versión anterior. `huellas_nuevas_distintas_en_rutas_nuevas` cuenta las huellas distintas de las rutas nuevas cuyo contenido tampoco aparecía en el APK anterior.

En los CSV, cuentan como ausentes las celdas vacías, los signos de interrogación, los guiones y los marcadores `NA` y `N/A`. Para calcular los valores registrados de una columna, resta su conteo de ausentes del total de filas. Los indicadores de recursos y tablas de texto se basan en coincidencias de nombres dentro del contenedor. La procedencia se verifica con los respaldos de origen.

Para consultar los cambios entre versiones desde PowerShell, puedes usar el informe versionado o cambiar la ruta por la de tu último análisis. [Consultar el inventario actual](datos/inventario.json).

```powershell
$informe = Get-Content -LiteralPath .\datos\inventario.json -Raw | ConvertFrom-Json
$informe.comparaciones_apk_offline | ForEach-Object {
    [pscustomobject]@{
        Desde       = $_.desde
        Hasta       = $_.hasta
        Nuevas      = $_.entradas.nuevas
        Retiradas   = $_.entradas.retiradas
        Modificadas = $_.entradas.modificadas
        Identicas   = $_.entradas.identicas
    }
} | Format-Table -AutoSize
```

## Resultados de referencia

El inventario inicial del 11 de diciembre de 2026 cubre diez archivos y ocho contenedores únicos. Coinciden por SHA-256 las dos copias del ZIP fuente y las dos del APK 0.15.0. [Consultar el inventario inicial](https://github.com/daniel684434-alt/heroes_war_rebuild/blob/f0d1c02a266bafb3d8e082f054366d7fe5439d8a/datos/inventario.json).

| APK anterior | APK posterior | Entradas nuevas | Retiradas | Modificadas | Idénticas |
| --- | --- | ---: | ---: | ---: | ---: |
| 0.6.0 | 0.14.0 | 107 | 0 | 11 | 477 |
| 0.14.0 | 0.15.0 | 9 | 0 | 13 | 582 |
| 0.15.0 | 0.21.0 | 124 | 0 | 14 | 590 |

El paso a 0.21.0 añade 106 PNG. Las 124 entradas nuevas tienen huellas distintas entre sí y respecto al APK anterior. Las tres tablas históricas del kit v09 y del ZIP fuente 0.15.0 coinciden por SHA-256. En `habilidades_niveles.csv` hay 678 valores registrados y 1.422 ausentes en la columna `known_value`, sobre 2.100 filas.

El respaldo del proyecto fuente corresponde a la versión 0.15.0 y la versión 0.21.0 se inventarió desde su APK. Queda pendiente contrastar los hallazgos con un respaldo de una instalación original.

## Actualizar el repositorio

El repositorio guarda el script `Inventariar.ps1`, esta guía y el inventario `datos/inventario.json`. Las listas de rutas, los respaldos y los resultados de trabajo se guardan en `local/` o `fuentes/`, carpetas ignoradas por Git. El informe conserva los nombres base de los archivos de entrada. Revísalos antes de publicar una actualización. [Consultar el script](Inventariar.ps1) y [los archivos ignorados](.gitignore).

En `main`, actualiza tu copia antes de iniciar una revisión.

```powershell
git pull --ff-only
```

Genera primero la revisión en `local/`. Para actualizar la referencia, genera el JSON versionado con la misma lista de fuentes y revisa los cambios.

```powershell
$archivos = Get-Content -LiteralPath .\local\fuentes.txt
.\Inventariar.ps1 -Archivos $archivos -Salida .\datos\inventario.json
git diff -- datos/inventario.json
```

Registra y sube el informe cuando el diff corresponda a la revisión.

```powershell
git add -- datos/inventario.json
git diff --cached --check
git commit -m "Actualiza el inventario de Heroes War"
git push origin main
```
