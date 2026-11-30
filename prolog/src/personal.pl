:- module(personal, [
    cargar_personal/2,
    titular/3,
    permiso_tarjeta/4
]).

:- use_module(library(csv)).
:- use_module(library(lists)).

cargar_personal(Ruta, personal(Personas)) :-
    csv_read_file(Ruta, Filas, [
        functor(fila),
        arity(4),
        strip(true),
        convert(false),
        encoding(utf8)
    ]),
    (   Filas = [fila(tarjeta, nombre, cargo, accesos)|Datos]
    ->  maplist(convertir_persona, Datos, Personas),
        validar_tarjetas_unicas(Personas)
    ;   throw(error(
            domain_error(encabezado_personal, Filas),
            cargar_personal/2
        ))
    ).

convertir_persona(
    fila(Tarjeta, Nombre, Cargo, AccesosTexto),
    persona(Tarjeta, Nombre, Cargo, Accesos)
) :-
    maplist(campo_no_vacio, [Tarjeta, Nombre, Cargo]),
    atomic_list_concat(Partes, ' ', AccesosTexto),
    exclude(==(''), Partes, Accesos),
    (   Accesos \= []
    ->  true
    ;   throw(error(
            domain_error(accesos_no_vacios, Tarjeta),
            cargar_personal/2
        ))
    ).

campo_no_vacio(Valor) :-
    (   atom(Valor), Valor \== ''
    ->  true
    ;   throw(error(
            domain_error(campo_no_vacio, Valor),
            cargar_personal/2
        ))
    ).

validar_tarjetas_unicas(Personas) :-
    findall(T, member(persona(T, _, _, _), Personas), Tarjetas),
    sort(Tarjetas, Unicas),
    (   same_length(Tarjetas, Unicas)
    ->  true
    ;   throw(error(
            domain_error(tarjetas_unicas, Tarjetas),
            cargar_personal/2
        ))
    ).

% Titularidad de referencia; no identifica al usuario de un evento.
titular(personal(Personas), Tarjeta, Nombre) :-
    member(persona(Tarjeta, Nombre, _, _), Personas).

% Se consulta una tarjeta y puerta concretas.
% "sin_permiso" solo significa que no figura en su lista de accesos.
permiso_tarjeta(personal(Personas), Tarjeta, Puerta, Resultado) :-
    must_be(atom, Tarjeta),
    must_be(atom, Puerta),
    (   memberchk(persona(Tarjeta, _, _, Accesos), Personas)
    ->  (   memberchk(Puerta, Accesos)
        ->  Resultado = autorizado
        ;   Resultado = sin_permiso
        )
    ;   Resultado = desconocido
    ).