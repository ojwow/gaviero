"""Por dónde se entra al clúster de mentira: Ingress, Gateway y HTTPRoute, y las direcciones de cada Service."""
import hashlib

HOUR = 3600
DAY = 24 * HOUR
GATEWAY = "apis/gateway.networking.k8s.io/v1"
RESOURCES = {(GATEWAY, "httproutes"), (GATEWAY, "gateways"), ("apis/discovery.k8s.io/v1", "endpointslices")}
# El puerto que declaran los pods. Los de `informes` declaran otro que el de su Service.
PORTS = {"informes": 3000}


def container_port(app):
    return [{"name": "http", "containerPort": PORTS.get(app, 8080), "protocol": "TCP"}]


def served(ingress):
    """El mismo Ingress, con su clase y la dirección que le da quien lo atiende."""
    ingress["spec"]["ingressClassName"] = "nginx"
    ingress["status"] = {"loadBalancer": {"ingress": [{"ip": "203.0.113.10"}]}}
    return ingress


def told(kind, status, reason, message, stamp):
    return {"type": kind, "status": status, "reason": reason, "message": message, "lastTransitionTime": stamp(DAY)}


def gateways(meta, stamp):
    return [{"metadata": meta("plataforma", "entrada", 40 * DAY),
             "spec": {"gatewayClassName": "istio", "listeners": [
                 {"name": "http", "port": 80, "protocol": "HTTP", "hostname": "*.tienda.com"},
                 {"name": "https", "port": 443, "protocol": "HTTPS", "hostname": "*.tienda.com"}]},
             "status": {"addresses": [{"type": "IPAddress", "value": "203.0.113.20"}],
                        "conditions": [told("Accepted", "True", "Accepted", "", stamp), told("Programmed", "True", "Programmed", "", stamp)]}}]


def httproutes(meta, stamp):
    def route(name, host, age, rules, accepted=("True", "Accepted", ""), refs=("True", "ResolvedRefs", "")):
        parent = {"group": "gateway.networking.k8s.io", "kind": "Gateway", "name": "entrada", "namespace": "plataforma"}
        return {"metadata": meta("tienda", name, age),
                "spec": {"parentRefs": [parent], "hostnames": [host], "rules": rules},
                "status": {"parents": [{"parentRef": parent, "controllerName": "istio.io/gateway-controller",
                                        "conditions": [told("Accepted", *accepted, stamp), told("ResolvedRefs", *refs, stamp)]}]}}

    def to(name, weight=1):
        return {"group": "", "kind": "Service", "name": name, "port": 80, "weight": weight}

    prefix = [{"path": {"type": "PathPrefix", "value": "/"}}]
    return [
        route("carrito", "carrito.tienda.com", 9 * DAY, [
            {"matches": prefix, "backendRefs": [to("carrito")]},
            {"matches": [{"path": {"type": "Exact", "value": "/antiguo"}}],
             "filters": [{"type": "RequestRedirect", "requestRedirect": {"hostname": "tienda.com"}}]}]),
        # Una parte del tráfico va a un Service que no existe.
        route("buscador", "buscar.tienda.com", 2 * DAY, [{"matches": prefix, "backendRefs": [to("buscador", 90), to("buscador-v5", 10)]}],
              refs=("False", "BackendNotFound", "backend(buscador-v5.tienda.svc.cluster.local) not found")),
        route("promos", "promos.otra.com", HOUR, [{"matches": prefix, "backendRefs": [to("web")]}],
              accepted=("False", "NoMatchingListenerHostname", "no hostnames matched parent hostname \"*.tienda.com\"")),
    ]


def slices(services, pods, meta):
    """Un EndpointSlice por Service con selector, con los pods que elige."""
    out = []
    for s in services:
        ns, name = s["metadata"]["namespace"], s["metadata"]["name"]
        selector = s["spec"].get("selector")
        if not selector:
            continue
        chosen = [p for p in pods if p.ns == ns and p.app == selector.get("app")]
        code = hashlib.sha1(f"{ns}/{name}".encode()).hexdigest()[:5]
        ends = [{"addresses": [f"10.42.{i // 250}.{i % 250 + 1}"], "conditions": {"ready": p.problem is None},
                 "targetRef": {"kind": "Pod", "namespace": ns, "name": p.name}} for i, p in enumerate(chosen)]
        out.append({"metadata": meta(ns, f"{name}-{code}", 9 * DAY, labels={"kubernetes.io/service-name": name}), "addressType": "IPv4",
                    "endpoints": ends, "ports": [{"port": 8080, "protocol": "TCP"}] if ends else []})
    return out
