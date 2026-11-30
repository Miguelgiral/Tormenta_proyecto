:- module(ubicaciones, [
    consultar_ubicacion/5
]).

:- use_module(personal).
:- use_module(library(error)).

% Evidencia recibida:
% acceso(IdEvidencia, Tarjeta, Desde, Hacia, SegundoUTC, Resultado)
%
% SegundoUTC es un entero de segundos POSIX.
% Esta primera consulta considera registros anteriores o iguales
% al instante consultado. No extrapola la ubicacion actual.

consultar_ubicacion(
    Personal, Accesos, Tarjeta, Instante, Respuesta
) :-
    must_be(atom, Tarjeta),
    must_be(integer, Instante),
    must_be(list, Accesos),
    maplist(validar_acceso, Accesos),
    (   once(personal:titular(Personal, Tarjeta, Nombre))
    ->  findall(
            observacion(Id, Desde, Hacia, Momento, Resultado),
            (
                member(
                    acceso(Id, Tarjeta, Desde, Hacia, Momento, Resultado),
                    Accesos
                ),
                Momento =< Instante
            ),
            Observaciones
        ),
        sort(Observaciones, Ordenadas),
        Respuesta = indeterminado(
            ubicacion_persona(Nombre, Instante),
            registros_tarjeta(Tarjeta, Ordenadas),
            limitaciones([
                tarjeta_no_identifica_portador,
                registro_no_demuestra_ubicacion_posterior,
                acceso_denegado_no_demuestra_cruce,
                ausencia_de_registros_no_demuestra_ausencia
            ])
        )
    ;   Respuesta = indeterminado(tarjeta_desconocida(Tarjeta))
    ).

validar_acceso(
    acceso(Id, Tarjeta, Desde, Hacia, Momento, Resultado)
) :-
    !,
    must_be(atom, Id),
    must_be(atom, Tarjeta),
    must_be(atom, Desde),
    must_be(atom, Hacia),
    must_be(integer, Momento),
    (   memberchk(Resultado, [ok, denegado])
    ->  true
    ;   throw(error(
            domain_error(resultado_acceso, Resultado),
            consultar_ubicacion/5
        ))
    ).

validar_acceso(Valor) :-
    throw(error(
        domain_error(registro_acceso, Valor),
        consultar_ubicacion/5
    )).