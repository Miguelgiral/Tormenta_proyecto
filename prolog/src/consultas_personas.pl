:- module(consultas_personas, [
    consultar_usuario_tarjeta/3
]).

:- use_module(personal).
:- use_module(library(error)).
:- use_module(library(lists)).

% Esta consulta utiliza solo referencias de personal.
% No dispone de pruebas sobre quien llevaba fisicamente la tarjeta.
%
% Los candidatos se limitan al personal conocido:
% no se afirma que constituyan todas las personas posibles del mundo.

consultar_usuario_tarjeta(
    Personal,
    Tarjeta,
    Respuesta
) :-
    must_be(atom, Tarjeta),
    findall(Nombre, titular(Personal, Tarjeta, Nombre), Titulares),
    responder_tarjeta(Titulares, Personal, Tarjeta, Respuesta).

responder_tarjeta([], _, Tarjeta,
    indeterminado(
        tarjeta_desconocida(Tarjeta),
        sin_referencia_de_titularidad
    )).

responder_tarjeta([Titular], Personal, Tarjeta,
    indeterminado(
        titular_nominal(Tarjeta, Titular),
        candidatos_personal_conocido(Candidatos),
        limitaciones([
            titularidad_no_demuestra_uso,
            sin_evidencia_de_custodia,
            sin_restricciones_de_ubicacion,
            candidatos_no_exhaustivos_fuera_del_personal
        ])
    )) :-
    findall(
        persona(Card, Nombre),
        personal:titular(Personal, Card, Nombre),
        Personas
    ),
    sort(Personas, Candidatos).

responder_tarjeta([A, B|Resto], _, Tarjeta,
    indeterminado(
        referencia_ambigua(Tarjeta),
        titulares([A, B|Resto])
    )).