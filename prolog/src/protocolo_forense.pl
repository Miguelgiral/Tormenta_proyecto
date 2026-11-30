:- module(protocolo_forense, [
    pregunta_forense/1,
    evaluar_forense/2
]).

:- encoding(utf8).

:- use_module(caso).
:- use_module(forense).
:- use_module(library(error)).
:- use_module(library(lists)).
:- use_module(library(apply)).

% Tipos de pregunta atendidos por este modulo.
pregunta_forense(who_in_module).
pregunta_forense(where_person).
pregunta_forense(who_used_card).
pregunta_forense(door_opened).
pregunta_forense(testimony_check).

version_inferencia('0.4.0').

% Intervalo maximo aceptado: tres dias. Evita consultas sin limite.
intervalo_maximo(259200).

evaluar_forense(Datos, Payload) :-
    requerido(Datos, query_id, Consulta),
    requerido(Datos, revision_id, Revision),
    requerido(Datos, view, Vista),
    maplist(must_be(atom), [Consulta, Revision, Vista]),
    (   memberchk(Vista, [original, corrected])
    ->  true
    ;   throw(error(domain_error(vista, Vista), evaluar_forense/2))
    ),
    requerido(Datos, question, Pregunta),
    requerido(Pregunta, type, Tipo),
    requerido(Pregunta, parameters, Parametros),
    must_be(dict, Parametros),
    requerido(Datos, snapshot, Snapshot),
    caso_desde_json(Snapshot, Caso),
    once(responder(Tipo, Parametros, Caso,
                   resultado(Outcome, Findings, Evidencias0), Extra)),
    sort(Evidencias0, Evidencias),
    supuestos_generales(Supuestos0),
    limites_generales(Limites0),
    Extra = extra(SupTipo, LimTipo, Avisos),
    append(Supuestos0, SupTipo, Supuestos),
    append(Limites0, LimTipo, Limites),
    version_inferencia(Version),
    Payload = _{
        query_id:Consulta,
        revision_id:Revision,
        view:Vista,
        outcome:Outcome,
        findings:Findings,
        evidence_ids:Evidencias,
        assumptions:Supuestos,
        limitations:Limites,
        warnings:Avisos,
        inference_version:Version
    }.


responder(who_in_module, P, Caso, R, extra([], Lim, Av)) :-
    modulo_parametro(Caso, P, Modulo),
    intervalo(P, T1, T2),
    contexto(Caso, [], Ctx),
    avisos(Ctx, Av),
    quien_en_modulo(Ctx, Modulo, T1, T2, R),
    Lim = ['Posible significa compatible con la evidencia; no demuestra que la persona estuviera alli.'].

responder(where_person, P, Caso, R, extra([], Lim, Av)) :-
    requerido(P, card, Tarjeta), must_be(atom, Tarjeta),
    requerido(P, at_epoch, T), epoch(T),
    contexto(Caso, [], Ctx),
    avisos(Ctx, Av),
    donde_persona(Ctx, Tarjeta, T, R),
    Lim = ['Una ubicacion unica se apoya en la hipotesis H y en los conteos de presencia.'].

responder(who_used_card, P, Caso, R, extra(Sup, Lim, Av)) :-
    requerido(P, card, Tarjeta), must_be(atom, Tarjeta),
    intervalo(P, T1, T2),
    contexto(Caso, [Tarjeta], Ctx),
    avisos(Ctx, Av),
    quien_uso_tarjeta(Ctx, Tarjeta, T1, T2, R),
    Sup = ['La tarjeta consultada se pone en duda: sus registros no se atribuyen a su titular.'],
    Lim = ['Los demas candidatos se descartan bajo H; sin H cualquier persona alcanzable seria candidata.'].

responder(door_opened, P, Caso, R, extra(Sup, Lim, Av)) :-
    requerido(P, door, Puerta), must_be(atom, Puerta),
    intervalo(P, T1, T2),
    contexto(Caso, [], Ctx),
    avisos(Ctx, Av),
    apertura_puerta(Ctx, Puerta, T1, T2, R),
    Sup = ['Una caida interior de al menos 5 grados entre lecturas consecutivas, con el exterior estable, indica apertura al exterior.'],
    Lim = ['La palanca de P8 no deja registro: una apertura sin tarjeta no identifica a quien salio.',
           'Una apertura no demuestra que alguien saliera ni que volviera.'].

responder(testimony_check, P, Caso, R, extra(Sup, Lim, Av)) :-
    intervalo(P, T1, T2),
    contexto(Caso, [], Ctx),
    avisos(Ctx, Av),
    contrastar_testimonios(Ctx, T1, T2, R),
    Sup = ['Un anuncio de corte con mas de 5 minutos de retraso se informa como discrepancia temporal.'],
    Lim = ['Solo se interpretan los patrones de texto documentados en testimonios.pl.',
           'Un testimonio compatible no queda demostrado; uno contradicho no implica mentira.'].

responder(Tipo, _, _, _, _) :-
    throw(error(domain_error(pregunta_forense, Tipo), evaluar_forense/2)).

avisos(Ctx, Avisos) :-
    Ctx = ctx(_, _, _, _, Lista),
    maplist(aviso_json, Lista, Avisos).

aviso_json(hipotesis_incompatible_con_conteos(T, Evs),
           _{type:hypothesis_incompatible_with_presence_counts,
             at_epoch:T, evidence_ids:Evs}).



modulo_parametro(Caso, P, Modulo) :-
    requerido(P, module, Modulo),
    must_be(atom, Modulo),
    caso_modulos(Caso, Ms),
    (   memberchk(Modulo, Ms)
    ->  true
    ;   throw(error(domain_error(modulo, Modulo), evaluar_forense/2))
    ).

intervalo(P, T1, T2) :-
    requerido(P, from_epoch, T1),
    requerido(P, to_epoch, T2),
    epoch(T1), epoch(T2),
    intervalo_maximo(Max),
    (   T1 =< T2, T2 - T1 =< Max
    ->  true
    ;   throw(error(domain_error(intervalo, T1-T2), evaluar_forense/2))
    ).

epoch(T) :-
    must_be(integer, T),
    (   T >= 0, T =< 253402300799
    ->  true
    ;   throw(error(domain_error(epoch, T), evaluar_forense/2))
    ).

requerido(Dict, Campo, Valor) :-
    must_be(dict, Dict),
    (   get_dict(Campo, Dict, Valor)
    ->  true
    ;   throw(error(domain_error(campo_obligatorio, Campo),
                    evaluar_forense/2))
    ).

supuestos_generales([
    'H: cada tarjeta no reportada perdida ni puesta en duda la porta su titular.',
    'Cada tramo entre modulos conectados requiere 120 segundos.',
    'Sin energia, las puertas internas con lector se desbloquean y no registran.',
    'Un lector queda sin energia si alguno de sus dos modulos esta en corte.',
    'La puerta exterior puede abrirse siempre con la palanca, sin registro.',
    'Fuera de los cortes registrados se supone energia.',
    'Una lectura de presencia vale para su minuto completo.',
    'Una hora aproximada de la bitacora se toma con un margen de diez minutos.',
    'Los tiempos son segundos POSIX en UTC.'
]).

limites_generales([
    'Un uso de tarjeta no demuestra quien la portaba.',
    'Un acceso denegado no es un cruce.',
    'La ausencia de registros no demuestra ausencia de personas.',
    'Los testimonios son indicios: se contrastan, no se asumen.',
    'Los conteos solo restringen en instantes con lecturas de todos los modulos con sensor.'
]).