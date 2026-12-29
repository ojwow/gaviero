# Desarrollo de Gaviero en Linux

Probado en Ubuntu 24.04 x86_64, sin tarjeta gráfica, con Blood 0.0.26 y wgpu-native v29.0.0.0.

## 1. Preparar el PC (una vez)

```sh
./install.sh --check    # dice qué paquetes faltan y con qué orden se instalan
./install.sh            # descarga Blood y wgpu-native, y de paso instala Gaviero
```

Blood queda en `~/.blood` y wgpu-native en `~/.local/wgpu-native`; el instalador comprueba el SHA-256 de los dos. El de Blood es el que publica el proyecto; el de wgpu-native es el del archivo que se probó aquí, porque el proyecto no publica ninguno.

Para las pruebas hacen falta además `python3`, `curl`, `xvfb`, `xdotool`, `imagemagick` (capturas) y `shellcheck`. En Ubuntu y Debian:

```sh
sudo apt install python3 curl xvfb xdotool imagemagick shellcheck
```

Sin tarjeta gráfica, `mesa-vulkan-drivers` trae lavapipe (Vulkan por software).

El instalador crea el compilador que usa Blood, `~/.local/wgpu-native/bin/wgpu-cc`, a partir de `tools/wgpu-cc.in`. El envoltorio que propone el README de `ui` no sirve cuando `ui` es una dependencia descargada. Los motivos están en [blood-notas.md](blood-notas.md#compilar-ui-en-linux).

## 2. Variables de cada terminal

```sh
export PATH="$HOME/.blood/bin:$PATH"
export BLOOD_CC="$HOME/.local/wgpu-native/bin/wgpu-cc"
```

## 3. Comprobar y probar

```sh
blood pkg fetch                 # la primera vez: baja las dependencias (necesita git)
blood check
blood test                      # todo
blood test app/view_table.blood # un archivo y lo que dependa de él
blood lint main.blood           # con rutas: sin ellas también revisa las dependencias
```

Si cambian las dependencias de `package.blood`: `blood pkg lock`.

## 4. Abrir la aplicación

Contra el clúster activo de `kubectl`:

```sh
blood run gaviero.main
```

Con el clúster de mentira del apartado 5:

```sh
PATH="$PWD/tools/fake:$PATH" blood run gaviero.main
```

Sale con `0` al cerrar la ventana y con `2` si no se pudo abrir.

Sin pantalla, y con captura:

```sh
blood build gaviero.main -o /tmp/gaviero
Xvfb :99 -screen 0 1280x800x24 &
export DISPLAY=:99
PATH="$PWD/tools/fake:$PATH" /tmp/gaviero &
sleep 3
import -window root ventana.png
```

El idioma sale de `LC_ALL`, `LC_MESSAGES` o `LANG`, y el tema claro u oscuro, del portal del escritorio (`gdbus`). No se le espera: Gaviero abre como estuviera el sistema la última vez, que guarda en `~/.local/state/gaviero/tema` (o en `XDG_STATE_HOME`), y si no se sabe, en oscuro. La letra se busca en `../share/gaviero/fonts` desde el programa y, si no está, en `assets/fonts`.

La ventana aparece arriba a la izquierda y sin marco, porque Xvfb no tiene gestor de ventanas. `xdotool` le manda clics y teclas.

## 5. Clúster de mentira

Para probar sin un clúster real, pon `tools/fake` la primera en `PATH`: ahí hay un `kubectl` de mentira que arranca `tools/fake_cluster.py` (solo necesita Python 3).

```sh
export PATH="$PWD/tools/fake:$PATH"
export GAVIERO_FAKE_ARGS="--workloads 500 --pods 3000 --delay 0.5 --forbid ingresses --log /tmp/gaviero.log"
```

- `--workloads N` y `--pods N`: tamaño. Las 20 cargas del prototipo (14 Deployments, 4 StatefulSets y 2 DaemonSets, con `pagos-api` a 1/3, `catalogo` a 10/12, `redis` a 2/3 y `web` y `puerta` desplegando) van siempre primero y suman 74 pods. Hay tres más que no son de ninguna: uno suelto y los de dos Jobs. De las que se añaden, siete de cada diez son Deployments. Además hay Jobs, CronJobs, autoescalado y seis nodos con su uso, siempre los mismos. El Service de `ofertas` lleva mal el selector y no elige ningún pod, los de los StatefulSets son headless y los DaemonSets no tienen: así se ven esos casos en el mapa.
- `--events N`: eventos de más, todos distintos y de pods que ya no existen. Los de siempre y las versiones de cada carga están en `tools/fake_observe.py`.
- `--delay S`: segundos antes de cada respuesta.
- `--forbid RECURSO`: responde 403 a esa lista, y se puede repetir. Los nombres son los de la API (`statefulsets`, `cronjobs`, `nodes`…), más `metrics` para el uso de los nodos y `objects` para los objetos de los recursos propios.
- `--down RECURSO`: responde 503 a esa lista, y se puede repetir. El resto del mapa tiene que salir igual.
- `--no-metrics`: el clúster no tiene metrics-server (404).
- `--only-namespace NS`: responde 403 a todo lo que no sea de ese namespace.
- `--session S`: la sesión caduca a los S segundos (401).
- `--crds N`: hasta N recursos propios, con esquemas de unos 60 KB y un operador cada quince. Para medir.
- `--no-operators`: sin OLM, sin OLM v1, sin nada de Helm y sin recursos propios. Los que hay si no están en `tools/fake_operators.py`: los del prototipo, uno de OLM v1 y uno, «Panel gratis», con direcciones tramposas.
- `--no-quota DEPLOY`: la cuota no deja crear los pods de ese deploy.
- `--prefix RUTA`: la API cuelga de esa ruta, como en Rancher. `--tls ARCHIVO`: sirve por HTTPS.
- `--expire-once`: el primer token de página ha caducado (410).
- `--log ARCHIVO`: anota `MÉTODO RUTA` de cada petición.
- `--log-rate N`: líneas por segundo que escribe cada contenedor (0,5 si no se dice). `--log-odd`: cada log empieza con una línea de 1 MB, un JSON largo, bytes sueltos y colores. `--log-cut S`: corta cada log a los S segundos. `--forbid log`: responde 403 a los logs.
- `--shake S`: a los S segundos se reinicia el contenedor de un pod de `carrito`, y a los 2S otro pod nuevo ocupa el sitio de uno.

El namespace del contexto es `tienda`; para otro, `GAVIERO_FAKE_NAMESPACE` (vacía: el contexto no tiene ninguno).

Las opciones se separan por espacios, así que ninguna puede llevarlos dentro. También se puede arrancar solo, con `python3 tools/fake_cluster.py --port 18080`.

### Un historial inventado

Para ver Latido lleno sin esperar un día:

```sh
tools/fake_history.py /tmp/estado                 # las cargas del prototipo, siete días
XDG_STATE_HOME=/tmp/estado PATH="$PWD/tools/fake:$PATH" blood run gaviero.main
```

Todo lo que escribe es inventado y es del clúster de mentira. Hay que abrir Gaviero enseguida: lo que tarde sale como hueco. `--workloads 500 --pods 3000 --dips 20` da un historial de unos 7 MB, el que usa `tools/bench.sh`; `--minutes 3`, uno que acaba de empezar.

### El archivo del historial

`latido-HUELLA`, en `~/.local/state/gaviero`; la huella sale de la dirección del clúster y del contexto. Es texto, una línea por apunte, y solo se añade. El formato está explicado en `heartbeat/history.blood`. Reglas que hay que mantener:

- Cada línea se entiende sola, y ninguna línea cortada se lee como otra que valga.
- Solo se apuntan cambios y, una vez por minuto, que la lista se ha seguido leyendo. Un hueco es que falte eso.
- Lo escribe la tarea `run_history`, nunca la ventana, y solo el Gaviero que tiene el cerrojo (`flock` sobre `latido-HUELLA.cerrojo`). Los demás lo prueban cada 5 s.
- Lo que no se puede escribir espera en memoria (4 MB) y se escribe después. Si no cabe, se tira y será un hueco: en el archivo nada se da por leído sin lo que se vio entonces.
- El que releva a otro Gaviero añade solo lo que leyó después de lo último de él (`take_over`), lista por lista.
- Al abrir y una vez al día, después de escribir, si le sobran líneas o tiene más de 8 días, se escribe otro y se cambia por él. Si eso falla, se sigue apuntando en el que hay. Queda una copia, `.antes`, del de otra versión y de uno del que se iba a olvidar casi todo, que puede ser por un reloj adelantado.
- Quien toma los apuntes son las tareas que piden las listas: con la ventana parada u oculta se sigue apuntando.

La conexión entera se prueba con esto (tarda unos 20 s, más la compilación):

```sh
tools/test_proxy.sh    # OK si todo va bien
```

Compila `tools/proxy_probe.blood` y comprueba, entre otras cosas, que el proxy muere al cerrar y con `kill -9`, que solo se hacen `GET` y que nunca se piden Secrets.

Lo que el proxy deja pasar y lo que no lo decide `kubectl`, así que se prueba con uno de verdad contra el clúster de mentira (necesita también `openssl`):

```sh
tools/test_kubectl.sh RUTA_DE_KUBECTL    # nunca usa tu configuración
```

Si Gaviero pasa a pedir algo nuevo, hay que añadirlo a `accepted_paths` en `cluster/proxy.blood` y a `tools/fake_kubectl`; si no, el proxy lo rechaza con un 403. Las listas de cualquier grupo con punto ya pasan, porque pueden ser de un CRD, menos las de `rejected_paths`, que son las que Kubernetes tiene en grupos así y Gaviero no usa.

De un pod solo se deja pasar `pods/NOMBRE/log`: el guion comprueba que `exec`, `attach`, `portforward`, `proxy` y lo demás no llegan al clúster, tampoco pidiendo cambiar de protocolo.

Los Secrets no pasan por el proxy, que filtra por ruta y no puede distinguir una lista sin contenido. Lo de Helm lo pregunta `operators/helm.blood` con `kubectl get secrets -A -l owner=helm -L name,version,status,modifiedAt --no-headers`, que pide al clúster una tabla (`as=Table`) sin contenido. Dos cosas que hay que mantener:

- `KUBERC=off`, en esta orden y en todas las de `kubectl` (`NO_PREFERENCES`, en `cluster/proxy.blood`). Desde kubectl 1.34, `~/.kube/kuberc` puede poner `yaml` como salida por defecto de `get`, y se imprimirían los Secrets enteros, o `disable-filter` en `proxy`, y pasaría todo. `tools/test_kubectl.sh` lo prueba con uno que hace las dos cosas.
- No contar columnas. Una etiqueta que falta sale en blanco, y el tipo de un Secret puede llevar espacios. El nombre y la revisión salen del nombre del Secret, y el resto solo se cree si la línea acaba repitiéndolos.

La aplicación entera, con su ventana, se prueba con esto (necesita `xdotool`, y `Xvfb` si no hay pantalla):

```sh
tools/test_app.sh    # OK si todo va bien
```

Comprueba que la ventana sale enseguida aunque el clúster tarde, que cerrarla corta lo que se esté pidiendo, que se abren un mapa y un pod con el teclado, que el buscador lleva a cualquier sitio, que los pods solo se piden con su pantalla abierta, que el filtro y `j`/`k` van con teclas de verdad, que el tema sigue al sistema y que nunca queda un proxy, tampoco con `kill -9`. También que sigue abierta si el proxy muere.

El instalador se prueba con `tools/test_install.sh`: usa una carpeta personal temporal, descarga unos 165 MB y tarda cerca de un minuto.

Contra un servidor de Kubernetes de verdad, creado para la prueba en este mismo PC (tarda unos 3 minutos):

```sh
tools/test_real.sh RUTA_DE_K3S [CAPTURA.png]
```

RUTA_DE_K3S es el binario de [k3s](https://github.com/k3s-io/k3s/releases); compruébale el SHA-256 antes. No hace falta instalarlo ni ser root. Usa su propia configuración de `kubectl` y no hereda las variables `K3S_*`, así que nunca toca tu clúster. Sin nodos, los pods se quedan en `Pending`. Necesita que el sistema deje crear espacios de nombres de usuario (`unshare -r`); Ubuntu 24.04 lo limita y ahí k3s puede no arrancar.

### Cómo van los logs

- `logs/stream_logs.blood` mira cada 2 s qué pods hay y abre una tarea y una conexión por contenedor (`follow=true`). Al cambiar de carga o de pantalla se cortan todas al momento.
- `logs/logs_board.blood` decide, sin red, qué se abre, qué se vuelve a pedir y qué ha acabado. Una lectura que se corta sigue con `sinceTime` y quita las líneas repetidas.
- Las tareas dejan las líneas en `LogDesk`, detrás del cerrojo de `Scribe`, y la ventana las recoge en cada tick. Entre varios pods, cada línea espera 0,3 s a las demás; la que llega más tarde va a su sitio.
- El recuadro es un solo control que pinta los renglones que caben (`paint_log`). Qué logs se leen lo dice solo `logs_on_screen`.
- Al guardar se usa la carpeta de descargas y no el diálogo del escritorio: el portal contesta con una señal a quien le llamó, y `gdbus call` se va del bus en cuanto acaba la llamada.

### Si el proxy muere antes

Una tarea vacía su salida cada medio segundo y mira si sigue vivo. Si ha muerto, Gaviero lo dice y ya no se recupera: hay que cerrarlo y abrirlo. No abre otro porque `--pdeathsig` va ligado al hilo que lo lanza, y solo sirve el principal.

### Dónde escucha el proxy

En `gaviero-XXXX/proxy.sock`, dentro de `XDG_RUNTIME_DIR` o, si no vale (no existe, o la ruta pasaría de los 107 bytes que admite un socket), de la carpeta temporal. La carpeta es 0700 y la crea Gaviero; el socket lo crea `kubectl`, también solo para tu usuario. Al salir se borran. Después de un `kill -9` se quedan, y los borra la siguiente Gaviero que se abra: reconoce los que ya no escucha nadie.

Para preguntar a mano: `curl --unix-socket RUTA http://localhost/apis/apps/v1/deployments`.

### Cómo muere el proxy

Al cerrar, Gaviero mata su `kubectl proxy`. Si Gaviero muere de golpe, lo mata Linux: se lanza con `setpriv --pdeathsig TERM`. Eso tiene dos límites conocidos:

- **Al arrancar:** si Gaviero muere en los milisegundos entre que lanza `setpriv` y que este pide la señal, el proxy se queda abierto.
- **kubectl con permisos especiales:** Linux borra esa petición al ejecutar un programa setuid o con *capabilities*. El lanzador de los snap es setuid, así que con el `kubectl` de snap el proxy se quedaría abierto. `install.sh` avisa.

En los dos casos queda un proxy que solo atiende a tu usuario y solo deja leer las listas de Gaviero; los Secrets no. Se ve con `pgrep -fa 'kubectl.*proxy'`.

## 6. Medir

```sh
tools/bench.sh
tools/bench.sh BINARIO mapa    # solo el mapa de una carga
```

Con 500 cargas y 3.000 pods inventados, mide cuánto tardan los primeros datos, cambiar de sección, un clic y el mapa, si la ventana responde con el clúster parado 5 s, y la CPU en reposo. También entra en Pods, con los 3.000 leídos, y mide la rueda, las teclas, el orden y la memoria. De Latido, con siete días de historial de esas 500 cargas, mide lo que tarda en verse, señalar un instante, cambiar el periodo, la rueda, la CPU en reposo (menos del 8 % de un núcleo) y la memoria (menos de 300 MB). De los logs, con 5.000 líneas por segundo entre cuatro pods, mide lo que tardan en verse, escribir en la búsqueda, parar y seguir, cuánto tarda en llegar una línea, que no se pierda ninguna y la memoria. Falla si se pasa de 1 s en los datos o el mapa, de 100 ms de mediana al cambiar de sección, de 150 ms de mediana en el clic, de 150 ms en cualquier movimiento por la lista de pods o de 250 ms en la respuesta. Abre su propia pantalla, así que no toca la tuya.

## 7. Diferencial

- La carpeta `differential`: `compare.blood` da las filas y `findings.blood`, las conclusiones; los dos son puros. `differential_tab.blood` elige la pareja y pide los datos (los dos pods y los eventos del roto).
- Una conclusión nueva es una rama en `cause_of` o `container_cause`, su texto en `text_differential.blood` y un test con el mensaje tal como lo escribe Kubernetes. «Comprobado» solo si un dato del clúster lo dice, y ese dato va en `proofs`; que dos cosas coincidan es siempre un indicio.
- Lo que Kubernetes pone distinto a cada pod sin que nadie lo pida (el volumen de su cuenta de servicio, el nodo que ata un DaemonSet, la zona que copia del nodo) no es una diferencia: ver `is_own_field` y `only_names`.

## 8. Angio

- La carpeta `angio`: `inlets.blood` lee Ingress, HTTPRoute y Gateway y decide cuál atiende una dirección; `backing.blood` lee lo que hay detrás (Service, EndpointSlice y pods), y `steps.blood` monta el recorrido. Salvo las peticiones, todo es puro.
- Quién gana: el host más concreto del clúster y, entre los suyos, la ruta más larga por trozos enteros. Con un host propio no se miran los generales. En un Ingress el asterisco es un solo nombre; en un HTTPRoute, varios.
- «Cortado» solo si un dato lo demuestra. Lo que no se ha podido leer, un `containerPort` distinto o un Ingress sin dirección dejan el paso sin confirmar.
- De varios destinos se enseña el peor, y si los demás van bien se dice qué parte del peso se pierde.
- No hay Routes de OpenShift todavía.
- En el mapa, un HTTPRoute sale como un Ingress (`Inlet.on_map`).
- Los casos del clúster de mentira están en `tools/fake_network.py`.

## 9. Publicar una versión

```sh
tools/package.sh 0.3.0
GAVIERO_BIN=RUTA/bin/gaviero tools/test_app.sh
```

El primero deja en `build/` el archivo para Linux y su SHA-256. Lleva el programa ya compilado, con wgpu-native dentro, y el mismo `install.sh`: si encuentra `bin/gaviero` a su lado, lo instala sin descargar ni compilar. El segundo prueba el programa del paquete, una vez descomprimido.

La glibc mínima es la del sistema donde se compila; el script dice cuál ha salido. Con Ubuntu 24.04 es la 2.38.

## 10. Windows

Experimental. Lo propio de cada sistema está en la carpeta `system`.

- Blood no sabe usar sockets Unix en Windows. `windows.blood` llama a las funciones de Windows y `direct_socket.blood` se las da a `http.HttpStream` como si fueran su TLS. No hay ningún puerto abierto. Ese camino también se prueba en Linux, con `LinuxSocket`.
- No hay `setpriv` ni `env`: a los procesos que arranca Gaviero los mata Blood si él muere, y las variables van en `Kubectl.env`.
- El tema y el idioma se le preguntan a `reg`, y las direcciones se abren con `rundll32`.
- La carpeta del socket y el historial van en `AppData\Local`, y la letra, en `fonts`, al lado del programa.

`tools/windows.ps1` lo compila y lo prueba con el `kubectl` de verdad y el clúster inventado. GitHub lo ejecuta al subir algo a la rama `windows` (`.github/workflows/windows.yml`) y deja el paquete para publicar, su SHA-256, las capturas y lo que ha dicho cada paso en el archivo `gaviero-windows`. El número de la versión está en ese `.yml`.
