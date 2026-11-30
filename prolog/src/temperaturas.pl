:- module(temperaturas, [
    consultar_temperatura/5
]).

:- use_module(library(error)).
:- use_module(library(lists)).

% Lecturas:
% lectura(IdEvidencia, Sensor, SegundoUTC, Celsius)
%
% Respuesta:
% evaluacion(Outcome, InstanteUltimo, LecturasDeSoporte)
% o indeterminado(Motivo).

consultar_temperatura(
    Lecturas, Sensor, Instante, Umbral, Respuesta
) :-
    must_be(list, Lecturas),
    must_be(atom, Sensor),
    must_be(integer, Instante),
    must_be(number, Umbral),
    maplist(validar_lectura, Lecturas),
    (   memberchk(Sensor, ['T-ALM', 'T-EXT'])
    ->  findall(
            Momento-lectura(Id, Sensor, Momento, Valor),
            (
                member(lectura(Id, Sensor, Momento, Valor), Lecturas),
                Momento =< Instante
            ),
            Candidatas
        ),
        resolver(Candidatas, Umbral, Respuesta)
    ;   Respuesta = indeterminado(sensor_desconocido)
    ).

validar_lectura(lectura(Id, Sensor, Momento, Valor)) :-
    !,
    must_be(atom, Id),
    must_be(atom, Sensor),
    must_be(integer, Momento),
    must_be(number, Valor).

validar_lectura(Valor) :-
    throw(error(
        domain_error(lectura_temperatura, Valor),
        consultar_temperatura/5
    )).

resolver([], _, indeterminado(sin_lecturas)).

resolver([Primera|Resto], Umbral,
    evaluacion(Outcome, UltimoInstante, Ultimas)) :-
    keysort([Primera|Resto], Ordenadas),
    reverse(Ordenadas, [UltimoInstante-_|_]),
    findall(
        Lectura,
        member(UltimoInstante-Lectura, Ordenadas),
        Repetidas
    ),
    sort(Repetidas, Ultimas),
    clasificar(Ultimas, Umbral, Outcome).

clasificar(Lecturas, Umbral, supported) :-
    forall(
        member(lectura(_, _, _, Valor), Lecturas),
        Valor < Umbral
    ),
    !.

clasificar(Lecturas, Umbral, contradicted) :-
    forall(
        member(lectura(_, _, _, Valor), Lecturas),
        Valor >= Umbral
    ),
    !.

clasificar(_, _, undetermined).