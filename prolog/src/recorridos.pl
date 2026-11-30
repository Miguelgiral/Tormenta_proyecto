:- module(recorridos, [
    consultar_recorrido/5
]).

:- use_module(estacion).
:- use_module(library(error)).
:- use_module(library(lists)).

% consultar_recorrido(+Estacion, +Desde, +Hasta, +Segundos, -Respuesta)
%
% Evalua posibilidad fisica en el grafo de referencia.
% No evalua permisos, energia ni identidad de quien se desplaza.
%
% Cada tramo requiere 120 segundos.
% Las rutas no repiten modulos: para comprobar existencia de un
% recorrido con tiempo maximo no es necesario introducir ciclos.

consultar_recorrido(Estacion, Desde, Hasta, Segundos, Respuesta) :-
    must_be(atom, Desde),
    must_be(atom, Hasta),
    must_be(integer, Segundos),
    (   Segundos < 0
    ->  throw(error(
            domain_error(tiempo_no_negativo, Segundos),
            consultar_recorrido/5
        ))
    ;   consultar_validado(Estacion, Desde, Hasta, Segundos, Respuesta)
    ).

consultar_validado(Estacion, Desde, Hasta, Segundos, Respuesta) :-
    (   once(modulo(Estacion, Desde)),
        once(modulo(Estacion, Hasta))
    ->  findall(
            ruta(Modulos, Puertas, Duracion),
            ruta_simple(
                Estacion, Desde, Hasta, Segundos,
                [Desde], Modulos, Puertas, Duracion
            ),
            Encontradas
        ),
        sort(Encontradas, Rutas),
        (   Rutas == []
        ->  Respuesta = imposible_fisicamente
        ;   Respuesta = posible_fisicamente(Rutas)
        )
    ;   Respuesta = indeterminado(modulo_desconocido)
    ).

ruta_simple(_, Actual, Destino, _, _, [Actual], [], 0) :-
    Actual == Destino.

ruta_simple(
    Estacion, Actual, Destino, Disponible,
    Visitados, [Actual|Modulos], [Puerta|Puertas], Duracion
) :-
    Actual \== Destino,
    Disponible >= 120,
    conexion(Estacion, Actual, Siguiente, Puerta, _),
    \+ memberchk(Siguiente, Visitados),
    Restante is Disponible - 120,
    ruta_simple(
        Estacion, Siguiente, Destino, Restante,
        [Siguiente|Visitados], Modulos, Puertas, Parcial
    ),
    Duracion is Parcial + 120.