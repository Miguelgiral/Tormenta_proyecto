:- module(movilidad, [
    cruce_sin_registro/5,
    alcance/4,
    llega_antes/4,
    listo_en/4,
    duracion_tramo/1
]).

:- use_module(caso).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(pairs)).


duracion_tramo(120).

% cruce_sin_registro(+Caso, +Puerta, +Listo, -Inicio, -Modo)
% Primer instante >= Listo en que se puede cruzar sin dejar registro.
cruce_sin_registro(Caso, Puerta, Listo, Inicio, Modo) :-
    puerta_caso(Caso, Puerta, A, B, Lector, _),
    (   Lector == false
    ->  Inicio = Listo, Modo = sin_lector
    ;   (A == 'EXT' ; B == 'EXT')
    ->  Inicio = Listo, Modo = palanca_emergencia
    ;   (sin_energia(Caso, A, Listo) ; sin_energia(Caso, B, Listo))
    ->  Inicio = Listo, Modo = desbloqueo_por_corte
    ;   proximo_corte(Caso, [A, B], Listo, Inicio),
        Modo = desbloqueo_por_corte
    ).

% alcance(+Caso, +Origenes, +Limite, -Mapa)
%
% Busqueda de llegada mas temprana (Dijkstra sobre Listo).
% Cada modulo se cierra una sola vez y el conjunto de modulos es finito:
% la busqueda termina aunque el grafo tenga ciclos (el anillo).
% Mapa: lista Modulo-e(Llegada, Listo, Camino), Camino en orden inverso.
alcance(Caso, Origenes, Limite, Mapa) :-
    foldl(insertar_origen, Origenes, [], Abiertos),
    dijkstra(Caso, Limite, Abiertos, [], Mapa).

insertar_origen(o(M, Llegada, Listo), Abiertos0, Abiertos) :-
    mejorar(M, e(Llegada, Listo, []), Abiertos0, Abiertos).

dijkstra(_, _, [], Cerrados, Cerrados) :- !.
dijkstra(Caso, Limite, Abiertos, Cerrados, Mapa) :-
    menor(Abiertos, M-E, Resto),
    E = e(_, Listo, Camino),
    findall(V-e(S, L2, [paso(P, M, V, S, Modo)|Camino]),
        ( Listo =< Limite,
          conexion_caso(Caso, M, V, P),
          \+ memberchk(V-_, Cerrados),
          cruce_sin_registro(Caso, P, Listo, S, Modo),
          S =< Limite,
          duracion_tramo(D),
          L2 is S + D
        ),
        Vecinos),
    foldl(mejorar_par, Vecinos, Resto, Abiertos1),
    dijkstra(Caso, Limite, Abiertos1, [M-E|Cerrados], Mapa).

conexion_caso(Caso, Desde, Hacia, Puerta) :-
    puerta_caso(Caso, Puerta, A, B, _, _),
    (   Desde == A, Hacia = B
    ;   Desde == B, Hacia = A
    ).

menor(Abiertos, Mejor, Resto) :-
    map_list_to_pairs(clave_listo, Abiertos, Pares),
    keysort(Pares, [_-Mejor|_]),
    selectchk(Mejor, Abiertos, Resto).

clave_listo(_-e(_, Listo, _), Listo).

mejorar_par(M-E, A0, A) :- mejorar(M, E, A0, A).

mejorar(M, E, Abiertos0, Abiertos) :-
    E = e(_, Listo, _),
    (   selectchk(M-e(L0, Listo0, C0), Abiertos0, Resto)
    ->  (   Listo < Listo0
        ->  Abiertos = [M-E|Resto]
        ;   Abiertos = [M-e(L0, Listo0, C0)|Resto]
        )
    ;   Abiertos = [M-E|Abiertos0]
    ).

% llega_antes(+Mapa, +Modulo, +T, -Camino)
% El modulo se alcanza con Llegada =< T.
llega_antes(Mapa, Modulo, T, Camino) :-
    memberchk(Modulo-e(Llegada, _, Inverso), Mapa),
    Llegada =< T,
    reverse(Inverso, Camino).

% listo_en(+Mapa, +Modulo, +T, -Camino)
% El modulo se alcanza con Listo =< T (puede iniciar un cruce en T).
listo_en(Mapa, Modulo, T, Camino) :-
    memberchk(Modulo-e(_, Listo, Inverso), Mapa),
    Listo =< T,
    reverse(Inverso, Camino).