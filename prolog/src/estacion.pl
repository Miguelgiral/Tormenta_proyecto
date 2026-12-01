:- module(estacion, [
    cargar_estacion/2,
    conexion/5,
    modulo/2,
    puerta/5
]).

:- encoding(utf8).
:- use_module(library(csv)).
:- use_module(library(lists)).

% cargar_estacion(+RutaCSV, -Estacion)
% Lee referencias desde el archivo real; no copia hechos manualmente.
% Los datos se pasan como argumento, sin assert ni retract.
cargar_estacion(Ruta, estacion(Puertas)) :-
    csv_read_file(Ruta, Filas, [
        functor(fila),
        arity(4),
        strip(true),
        convert(false),
        encoding(utf8)
    ]),
    (   Filas = [fila(puerta, modulo_1, modulo_2, lector_tarjeta)|Datos]
    ->  maplist(convertir_puerta, Datos, Puertas),
        validar_codigos_unicos(Puertas)
    ;   throw(error(
            domain_error(encabezado_estacion, Filas),
            cargar_estacion/2
        ))
    ).

convertir_puerta(
    fila(Codigo, Modulo1, Modulo2, LectorTexto),
    puerta(Codigo, Modulo1, Modulo2, Lector)
) :-
    validar_modulo(Modulo1),
    validar_modulo(Modulo2),
    (   Modulo1 \== Modulo2
    ->  true
    ;   throw(error(
            domain_error(modulos_distintos, Codigo),
            cargar_estacion/2
        ))
    ),
    convertir_lector(LectorTexto, Lector).

validar_modulo(Modulo) :-
    (   memberchk(Modulo, ['COM', 'DOR', 'LAB-A', 'LAB-B',
                          'GEN', 'RAD', 'ALM', 'EXT'])
    ->  true
    ;   throw(error(
            domain_error(modulo_estacion, Modulo),
            cargar_estacion/2
        ))
    ).

convertir_lector(si, true) :- !.
convertir_lector(no, false) :- !.
convertir_lector(Valor, _) :-
    throw(error(
        domain_error(lector_tarjeta, Valor),
        cargar_estacion/2
    )).

validar_codigos_unicos(Puertas) :-
    findall(Codigo, member(puerta(Codigo, _, _, _), Puertas), Codigos),
    sort(Codigos, Unicos),
    (   same_length(Codigos, Unicos)
    ->  true
    ;   throw(error(
            domain_error(codigos_puerta_unicos, Codigos),
            cargar_estacion/2
        ))
    ).

puerta(estacion(Puertas), Codigo, Modulo1, Modulo2, Lector) :-
    member(puerta(Codigo, Modulo1, Modulo2, Lector), Puertas).

% Las conexiones físicas se pueden recorrer en ambos sentidos.
conexion(Estacion, Desde, Hacia, Codigo, Lector) :-
    puerta(Estacion, Codigo, A, B, Lector),
    (   Desde = A, Hacia = B
    ;   Desde = B, Hacia = A
    ).

modulo(estacion(Puertas), Modulo) :-
    findall(M,
        (member(puerta(_, A, B, _), Puertas), (M = A ; M = B)),
        Repetidos),
    sort(Repetidos, Modulos),
    member(Modulo, Modulos).