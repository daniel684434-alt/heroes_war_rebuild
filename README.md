# Inventario de Heroes War

Herramienta local de PowerShell 7 para inventariar paquetes ZIP y APK, comparar versiones y medir la completitud de las tablas históricas. El [informe inicial](datos/inventario.json) se generó con los archivos disponibles el 11 de diciembre de 2026.

## Resultados

- De diez contenedores revisados, ocho tienen un SHA-256 distinto. Las dos copias del ZIP fuente y las dos copias del APK 0.15.0 coinciden por contenido.
- El APK 0.21.0 tiene 124 entradas nuevas, 14 modificadas y 590 idénticas respecto al 0.15.0. Entre las nuevas hay 106 PNG. Las 124 huellas son distintas entre sí y nuevas respecto al APK anterior.
- Las tres tablas históricas coinciden por SHA-256 entre el kit v09 y el ZIP fuente 0.15.0. En `habilidades_niveles.csv`, 678 de 2.100 filas tienen `known_value` y 1.422 siguen pendientes.
- La copia local del proyecto fuente corresponde a 0.15.0. La versión 0.21.0 está disponible como APK. La procedencia de los archivos de una instalación original queda pendiente de contrastar con un respaldo de esa instalación.

## Repetir el inventario

Desde esta carpeta, abre PowerShell 7 y usa la lista de fuentes que quedó preparada en el equipo. La ruta `local/` es para los archivos propios de cada equipo.

```powershell
$archivos = Get-Content -LiteralPath .\local\fuentes.txt
.\Inventariar.ps1 -Archivos $archivos
```

También puedes pasar archivos de otra carpeta. El parámetro `-Salida` permite elegir dónde guardar el JSON.

```powershell
.\Inventariar.ps1 -Archivos 'D:\copias\respaldo.zip', 'D:\copias\HeroesWar_Offline_0.21.0.apk' -Salida '.\local\revision.json'
```

El informe registra tamaños, conteos, huellas y nombres de los contenedores. Usa el SHA-256 completo para detectar copias. La comparación de APK ordena las versiones `HeroesWar_Offline_<versión>.apk` y usa las rutas internas y el SHA-256 de sus entradas para calcular las diferencias. Los formatos ZIP, APK, OBB, APKS y XAPK se leen como contenedores ZIP.

Para las tablas históricas, cada celda vacía, `?`, `??`, guion, `NA` o `N/A` cuenta como ausente. Los indicadores de posibles familias de recursos se calculan a partir de nombres relacionados dentro de un mismo directorio. Un grupo de cuatro coincidencias indica dónde conviene verificar la procedencia en el siguiente respaldo.
