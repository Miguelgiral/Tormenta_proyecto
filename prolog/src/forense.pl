:- module(forense, [
    contexto/3,
    quien_en_modulo/5,
    donde_persona/4,
    quien_uso_tarjeta/5,
    apertura_puerta/5,
    contrastar_testimonios/4,
    puede_estar/5
]).

:- encoding(utf8).

:- use_module(caso).
:- use_module(movilidad).
:- use_module(testimonios).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(pairs)).



% ctx(Caso, Reportes, Dudosas, Conjuntos, Avisos)
% Conjuntos: conjunto(Persona, Instante, Modulos, Evidencias),
% obtenidos al resolver los conteos de presencia bajo H.
contexto(Caso, Dudosas, ctx(Caso, Reportes, Dudosas, Conjuntos, Avisos)) :-
    tarjetas_reportadas_perdidas(Caso, Reportes),
    Base = ctx(Caso, Reportes, Dudosas, [], []),
    conjuntos_presencia(Base, Conjuntos, Avisos).

ctx_caso(ctx(C, _, _, _, _), C).
ctx_avisos(ctx(_, _, _, _, A), A).

personas(Ctx, Tarjetas) :-
    ctx_caso(Ctx, Caso),
    findall(T, persona_caso(Caso, T, _, _), Tarjetas).


% Un acceso cuenta como cruce de su titular solo bajo H.
cruce_atribuido(Ctx, Persona, ancla(T, cruce(D, H, Ev, P))) :-
    Ctx = ctx(Caso, Reportes, Dudosas, _, _),
    \+ memberchk(Persona, Dudosas),
    caso_accesos(Caso, Accesos),
    member(acceso(Ev, Persona, P, D, H, T, ok), Accesos),
    \+ ( member(reporte(Persona, Desde, _), Reportes), Desde =< T ).

anclas(Ctx, Persona, Anclas) :-
    findall(A, cruce_atribuido(Ctx, Persona, A), Cruces0),
    sin_duplicados(Cruces0, Cruces),
    Ctx = ctx(_, _, _, Conjuntos, _),
    findall(ancla(T, conjunto(Ms, Evs)),
            member(conjunto(Persona, T, Ms, Evs), Conjuntos), Cs),
    append(Cruces, Cs, Todas),
    msort(Todas, Anclas).

% Dos registros identicos (misma tarjeta, puerta y segundo) son un cruce.
sin_duplicados(Cruces0, Cruces) :-
    msort(Cruces0, Ordenados),
    quitar_repetidos(Ordenados, Cruces).

quitar_repetidos([], []).
quitar_repetidos([A], [A]) :- !.
quitar_repetidos([ancla(T, cruce(D, H, E1, P)), ancla(T, cruce(D, H, _, P))|R], S) :-
    !,
    quitar_repetidos([ancla(T, cruce(D, H, E1, P))|R], S).
quitar_repetidos([A|R], [A|S]) :-
    quitar_repetidos(R, S).

dividir(Anclas, T, Previa, Siguiente) :-
    include(ancla_hasta(T), Anclas, Antes),
    exclude(ancla_hasta(T), Anclas, Despues),
    (   last(Antes, Previa0) -> Previa = Previa0 ; Previa = ninguna ),
    (   Despues = [Sig|_] -> Siguiente = Sig ; Siguiente = ninguna ).

ancla_hasta(T, ancla(Ta, _)) :- Ta =< T.

origenes(Caso, ninguna, Os) :-
    caso_modulos(Caso, Ms),
    findall(o(M, 0, 0), member(M, Ms), Os).
origenes(_, ancla(T, cruce(_, H, _, _)), [o(H, T, L)]) :-
    duracion_tramo(D), L is T + D.
origenes(_, ancla(T, conjunto(Ms, _)), Os) :-
    findall(o(M, T, T), member(M, Ms), Os).


puede_estar(Ctx, Persona, Modulo, T, Veredicto) :-
    ctx_caso(Ctx, Caso),
    (   presencia_cero(Caso, Modulo, T, Ev)
    ->  Veredicto = descartado(presencia_cero(Ev))
    ;   anclas(Ctx, Persona, Anclas),
        dividir(Anclas, T, Previa, Siguiente),
        (   alcanza(Caso, Previa, Siguiente, Modulo, T, inicio(T, T), Camino)
        ->  Veredicto = posible(Camino, [Previa, Siguiente])
        ;   Veredicto = descartado(inalcanzable([Previa, Siguiente]))
        )
    ).

% Como puede_estar, pero exige ademas un cruce en T (uso de tarjeta).
% Despues del cruce la persona queda en Destino con Listo = T + 120.
puede_cruzar(Ctx, Persona, Desde, Destino, T, Resultado, Veredicto) :-
    ctx_caso(Ctx, Caso),
    anclas(Ctx, Persona, Anclas),
    dividir(Anclas, T, Previa, Siguiente),
    duracion_tramo(D),
    (   Resultado == ok
    ->  Final = Destino, Continuacion = inicio(T, T + D)
    ;   Final = Desde, Continuacion = inicio(T, T)
    ),
    (   presencia_cero(Caso, Desde, T, Ev)
    ->  Veredicto = descartado(presencia_cero(Ev))
    ;   alcanza_previa(Caso, Previa, Desde, T, Camino),
        cumple_siguiente(Caso, Final, Continuacion, Siguiente)
    ->  Veredicto = posible(Camino, [Previa, Siguiente])
    ;   Veredicto = descartado(inalcanzable([Previa, Siguiente]))
    ).

alcanza(Caso, Previa, Siguiente, Modulo, T, _, Camino) :-
    origenes(Caso, Previa, Os),
    alcance(Caso, Os, T, Mapa),
    llega_antes(Mapa, Modulo, T, Camino),
    memberchk(Modulo-e(_, Listo, _), Mapa),
    R is max(T, Listo),
    cumple_siguiente(Caso, Modulo, inicio(T, R), Siguiente).

alcanza_previa(Caso, Previa, Modulo, T, Camino) :-
    origenes(Caso, Previa, Os),
    alcance(Caso, Os, T, Mapa),
    llega_antes(Mapa, Modulo, T, Camino).

cumple_siguiente(_, _, _, ninguna) :- !.
cumple_siguiente(Caso, Modulo, inicio(T, R0), ancla(Tb, cruce(D, _, _, _))) :-
    R is R0,
    alcance(Caso, [o(Modulo, T, R)], Tb, Mapa),
    listo_en(Mapa, D, Tb, _).
cumple_siguiente(Caso, Modulo, inicio(T, R0), ancla(Tc, conjunto(Ms, _))) :-
    R is R0,
    alcance(Caso, [o(Modulo, T, R)], Tc, Mapa),
    member(M, Ms),
    llega_antes(Mapa, M, Tc, _),
    !.

% Una lectura de presencia vale para su minuto [Tr, Tr + 60).
presencia_cero(Caso, Modulo, T, Ev) :-
    caso_presencias(Caso, Ps),
    member(presencia(Ev, Tr, Modulo, 0), Ps),
    Tr =< T, T < Tr + 60,
    !.


conjuntos_presencia(Base, Conjuntos, Avisos) :-
    ctx_caso(Base, Caso),
    instantes_completos(Caso, Instantes),
    foldl(resolver_instante(Base), Instantes, []-[], Conjuntos-Avisos).

instantes_completos(Caso, Instantes) :-
    caso_modulos_con_sensor(Caso, ConSensor),
    caso_presencias(Caso, Ps),
    findall(T, member(presencia(_, T, _, _), Ps), Ts0),
    sort(Ts0, Ts),
    include(completo(Ps, ConSensor), Ts, Instantes).

completo(Ps, ConSensor, T) :-
    forall(member(M, ConSensor), memberchk(presencia(_, T, M, _), Ps)).

resolver_instante(Base, T, C0-A0, C-A) :-
    ctx_caso(Base, Caso),
    caso_presencias(Caso, Ps),
    findall(M-N, member(presencia(_, T, M, N), Ps), Conteos),
    findall(Ev, member(presencia(Ev, T, _, _), Ps), Evs),
    personas(Base, Personas),
    caso_modulos(Caso, Modulos),
    findall(P-Opciones,
        ( member(P, Personas),
          findall(M, ( member(M, Modulos),
                       puede_estar(Base, P, M, T, posible(_, _)) ),
                  Opciones) ),
        Dominios),
    findall(Asig, asignar(Dominios, Conteos, Asig), Asignaciones),
    (   Asignaciones == []
    ->  C = C0,
        A = [hipotesis_incompatible_con_conteos(T, Evs)|A0]
    ;   findall(conjunto(P, T, Ms, Evs),
            ( member(P-_, Dominios),
              findall(M, ( member(As, Asignaciones),
                           memberchk(P-M, As) ), Ms0),
              sort(Ms0, Ms) ),
            Nuevos),
        append(C0, Nuevos, C),
        A = A0
    ).

asignar(Dominios, Conteos, Asignacion) :-
    asignar(Dominios, Conteos, [], Asignacion).

asignar([], Conteos, Acc, Acc) :-
    forall(member(M-N, Conteos), contar(Acc, M, N)).
asignar([P-Opciones|Resto], Conteos, Acc, Asignacion) :-
    member(M, Opciones),
    (   memberchk(M-N, Conteos)
    ->  contar(Acc, M, K), K < N
    ;   true
    ),
    asignar(Resto, Conteos, [P-M|Acc], Asignacion).

contar(Asignacion, M, N) :-
    aggregate_all(count, member(_-M, Asignacion), N).



quien_en_modulo(Ctx, Modulo, T1, T2, Resultado) :-
    ctx_caso(Ctx, Caso),
    instantes_muestra(Caso, Ctx, T1, T2, Instantes),
    personas(Ctx, Personas),
    findall(F, ( member(P, Personas),
                 evaluar_persona_intervalo(Ctx, P, Modulo, Instantes, F) ),
            PorPersona),
    hechos_modulo(Caso, Modulo, T1, T2, Lecturas, Cruces),
    indicios_testimonio_modulo(Ctx, Modulo, T1, T2, Testimonios),
    include(es_posible, PorPersona, Posibles),
    (   ( member(L, Lecturas), L.people > 0 ; Cruces \== [] )
    ->  Outcome = supported
    ;   Posibles == []
    ->  Outcome = contradicted
    ;   Outcome = undetermined
    ),
    findall(Ev, ( member(D, Lecturas), Ev = D.evidence_id ), E1),
    findall(Ev, ( member(D, Cruces), Ev = D.evidence_id ), E2),
    evidencias_de(PorPersona, E3),
    evidencias_de(Testimonios, E4),
    append([E1, E2, E3, E4], Es),
    Resultado = resultado(Outcome,
        [_{module:Modulo, from_epoch:T1, to_epoch:T2,
           presence_readings:Lecturas,
           card_crossings:Cruces,
           people:PorPersona,
           testimonies:Testimonios}],
        Es).

es_posible(D) :- D.status == possible.

instantes_muestra(Caso, Ctx, T1, T2, Instantes) :-
    caso_accesos(Caso, As),
    findall(T, ( member(acceso(_, _, _, _, _, T, _), As),
                 T >= T1, T =< T2 ), Ta),
    caso_cortes(Caso, Cs),
    findall(T, ( member(corte(I, F, _, _, _), Cs),
                 member(T, [I, F]), T >= T1, T =< T2 ), Tc),
    caso_presencias(Caso, Ps),
    findall(T, ( member(presencia(_, T, _, _), Ps),
                 T >= T1, T =< T2 ), Tp),
    Ctx = ctx(_, _, _, Conjuntos, _),
    findall(T, ( member(conjunto(_, T, _, _), Conjuntos),
                 T >= T1, T =< T2 ), Tj),
    append([[T1, T2], Ta, Tc, Tp, Tj], Todos),
    sort(Todos, Instantes).

evaluar_persona_intervalo(Ctx, P, Modulo, Instantes, D) :-
    ctx_caso(Ctx, Caso),
    persona_caso(Caso, P, Nombre, EvP),
    findall(T-V, ( member(T, Instantes),
                   puede_estar(Ctx, P, Modulo, T, V) ), Vs),
    (   member(T-posible(Camino, Anclas), Vs)
    ->  anclas_json(Anclas, AJ, EvA),
        camino_json(Camino, CJ, EvC),
        append([[EvP], EvA, EvC], Evs0), sort(Evs0, Evs),
        D = _{card:P, name:Nombre, status:possible, at_epoch:T,
              path:CJ, anchors:AJ, evidence_ids:Evs}
    ;   findall(R, ( member(_-descartado(M), Vs), motivo_json(M, R) ), Rs0),
        sort(Rs0, Rs),
        findall(E, ( member(R, Rs), member(E, R.evidence_ids) ), Evs0),
        sort([EvP|Evs0], Evs),
        D = _{card:P, name:Nombre, status:excluded, reasons:Rs,
              evidence_ids:Evs}
    ).

hechos_modulo(Caso, Modulo, T1, T2, Lecturas, Cruces) :-
    caso_presencias(Caso, Ps),
    findall(_{evidence_id:Ev, at_epoch:T, people:N},
        ( member(presencia(Ev, T, Modulo, N), Ps), T >= T1, T =< T2 ),
        Lecturas),
    caso_accesos(Caso, As),
    findall(_{evidence_id:Ev, card:C, door:P, from:D, to:H, at_epoch:T},
        ( member(acceso(Ev, C, P, D, H, T, ok), As),
          T >= T1, T =< T2,
          (D == Modulo ; H == Modulo) ),
        Cruces).

indicios_testimonio_modulo(Ctx, Modulo, T1, T2, Indicios) :-
    ctx_caso(Ctx, Caso),
    afirmaciones(Caso, As),
    findall(I,
        ( member(A, As),
          A = afirmacion(_, _, ubicacion(_, Modulo), A1, A2, _),
          integer(A1), A1 =< T2, A2 >= T1,
          afirmacion_json(A, I) ),
        Indicios).


donde_persona(Ctx, Persona, T, Resultado) :-
    ctx_caso(Ctx, Caso),
    (   persona_caso(Caso, Persona, Nombre, EvP)
    ->  caso_modulos(Caso, Modulos),
        findall(_{module:M, status:S, detail:Det, evidence_ids:Es},
            ( member(M, Modulos),
              puede_estar(Ctx, Persona, M, T, V),
              veredicto_json(V, S, Det, Es) ),
            PorModulo),
        include(es_posible, PorModulo, Posibles),
        length(Posibles, K),
        (   K =:= 1 -> Outcome = supported
        ;   K =:= 0 -> Outcome = contradicted
        ;   Outcome = undetermined
        ),
        indicios_testimonio_persona(Ctx, Persona, T, Testimonios),
        estado_tarjeta(Ctx, Persona, EstadoTarjeta, EvTarjeta),
        registros_cercanos(Caso, Persona, T, Registros),
        evidencias_de(PorModulo, E1),
        evidencias_de(Testimonios, E2),
        evidencias_de(Registros, E3),
        append([[EvP], E1, E2, E3, EvTarjeta], Es),
        findall(M, ( member(D, Posibles), M = D.module ), Ms),
        Resultado = resultado(Outcome,
            [_{card:Persona, name:Nombre, at_epoch:T,
               possible_modules:Ms,
               modules:PorModulo,
               card_status:EstadoTarjeta,
               nearby_card_records:Registros,
               testimonies:Testimonios}],
            Es)
    ;   Resultado = resultado(undetermined,
            [_{reason:persona_desconocida, card:Persona}], [])
    ).

% Registros de la tarjeta de la persona a menos de 30 minutos.
% Un DENEGADO se muestra como intento, nunca como cruce.
registros_cercanos(Caso, Tarjeta, T, Registros) :-
    caso_accesos(Caso, As),
    findall(_{evidence_id:Ev, door:P, from:D, to:H, at_epoch:Ta,
              result:R, crossing:C, evidence_ids:[Ev]},
        ( member(acceso(Ev, Tarjeta, P, D, H, Ta, R), As),
          abs(Ta - T) =< 1800,
          ( R == ok -> C = crossed ; C = no_crossing_access_denied ) ),
        Registros).

indicios_testimonio_persona(Ctx, Persona, T, Indicios) :-
    ctx_caso(Ctx, Caso),
    afirmaciones(Caso, As),
    Desde is T - 1800, Hasta is T + 1800,
    findall(I,
        ( member(A, As),
          A = afirmacion(_, _, Tipo, A1, A2, _),
          ( Tipo = ubicacion(identidad(Persona, _, _), _)
          ; Tipo = destino(identidad(Persona, _, _), _) ),
          integer(A1), A1 =< Hasta, A2 >= Desde,
          afirmacion_json(A, I) ),
        Indicios).

estado_tarjeta(Ctx, Persona, Estado, Evs) :-
    Ctx = ctx(_, Reportes, Dudosas, _, _),
    (   member(reporte(Persona, Desde, Ev), Reportes)
    ->  Estado = _{status:reported_lost, since_epoch:Desde,
                   evidence_ids:[Ev]},
        Evs = [Ev]
    ;   memberchk(Persona, Dudosas)
    ->  Estado = _{status:in_question, evidence_ids:[]}, Evs = []
    ;   Estado = _{status:assumed_with_holder, evidence_ids:[]}, Evs = []
    ).


quien_uso_tarjeta(Ctx, Tarjeta, T1, T2, Resultado) :-
    ctx_caso(Ctx, Caso),
    caso_accesos(Caso, As),
    findall(acceso(Ev, Tarjeta, P, D, H, T, R),
        ( member(acceso(Ev, Tarjeta, P, D, H, T, R), As),
          T >= T1, T =< T2 ),
        Usos0),
    sort(Usos0, Usos),
    (   persona_caso(Caso, Tarjeta, Titular, EvT)
    ->  TitularJ = _{card:Tarjeta, name:Titular}, EvsT = [EvT]
    ;   TitularJ = null, EvsT = []
    ),
    estado_tarjeta(Ctx, Tarjeta, Estado, EvE),
    maplist(evaluar_uso(Ctx), Usos, PorUso),
    findall(N, ( member(U, PorUso), length(U.candidates, N) ), Ns),
    (   Usos == []
    ->  Outcome = undetermined
    ;   memberchk(0, Ns)
    ->  Outcome = contradicted
    ;   forall(member(N, Ns), N =:= 1)
    ->  Outcome = supported
    ;   Outcome = undetermined
    ),
    evidencias_de(PorUso, E1),
    append([EvsT, EvE, E1], Es),
    Resultado = resultado(Outcome,
        [_{card:Tarjeta, holder:TitularJ, card_status:Estado,
           uses:PorUso}],
        Es).

evaluar_uso(Ctx, acceso(Ev, Tarjeta, Puerta, Desde, Hacia, T, R), D) :-
    ctx_caso(Ctx, Caso),
    personas(Ctx, Personas),
    findall(_{card:P, name:N, status:S, detail:Det, evidence_ids:Es},
        ( member(P, Personas),
          persona_caso(Caso, P, N, _),
          puede_cruzar(Ctx, P, Desde, Hacia, T, R, V),
          veredicto_json(V, S, Det, Es) ),
        Evaluadas),
    findall(X, ( member(X, Evaluadas), X.status == possible ), Cands),
    findall(C, ( member(X, Cands), get_dict(card, X, C) ), Tarjetas),
    permiso(Caso, Tarjeta, Puerta, Permiso),
    (   R == ok -> Cruce = crossed ; Cruce = no_crossing_access_denied ),
    evidencias_de(Evaluadas, EvsEval),
    sort([Ev|EvsEval], Evs),
    D = _{evidence_id:Ev, door:Puerta, from:Desde, to:Hacia, at_epoch:T,
          result:R, crossing:Cruce, card_permission:Permiso,
          candidates:Tarjetas, evaluations:Evaluadas,
          evidence_ids:Evs}.

permiso(Caso, Tarjeta, Puerta, Permiso) :-
    caso_personas(Caso, Ps),
    (   memberchk(persona(Tarjeta, _, _, Accesos, _), Ps)
    ->  (   memberchk(Puerta, Accesos) -> Permiso = authorized
        ;   Permiso = not_authorized
        )
    ;   Permiso = unknown_card
    ).


apertura_puerta(Ctx, Puerta, T1, T2, Resultado) :-
    ctx_caso(Ctx, Caso),
    (   puerta_caso(Caso, Puerta, A, B, Lector, EvP)
    ->  caso_accesos(Caso, As),
        findall(_{evidence_id:Ev, card:C, at_epoch:T, result:R},
            ( member(acceso(Ev, C, Puerta, _, _, T, R), As),
              T >= T1, T =< T2 ),
            Registros),
        include(registro_ok, Registros, Cruces),
        (   B == 'EXT' -> Interior = A ; Interior = B ),
        indicio_termico(Caso, Interior, T1, T2, Termico),
        afirmaciones(Caso, Afs),
        findall(I, ( member(Af, Afs),
                     Af = afirmacion(_, _, puerta_exterior_oida, A1, A2, _),
                     (A == 'EXT' ; B == 'EXT'),
                     integer(A1), A1 =< T2, A2 >= T1,
                     afirmacion_json(Af, I) ),
                Testimonios),
        cortes_en(Caso, A, T1-T2, CA), cortes_en(Caso, B, T1-T2, CB),
        append(CA, CB, Cortes0), sort(Cortes0, Cortes),
        maplist(corte_json, Cortes, CortesJ),
        modo_sin_registro(A, B, Lector, Cortes, Modo),
        (   Cruces \== []
        ->  Outcome = supported, Base = registro_de_tarjeta
        ;   Termico = [_|_]
        ->  Outcome = supported, Base = indicio_termico
        ;   Modo == bloqueada
        ->  Outcome = contradicted, Base = puerta_bloqueada_sin_registro
        ;   Outcome = undetermined, Base = sin_evidencia_suficiente
        ),
        ventana(Termico, T1, T2, V1, V2),
        quien_en_modulo(Ctx, Interior, V1, V2,
                        resultado(_, [Interiores], _)),
        include(es_posible, Interiores.people, Candidatos),
        evidencias_de(Registros, E1),
        evidencias_de(Termico, E2),
        evidencias_de(Testimonios, E3),
        evidencias_de(CortesJ, E4),
        evidencias_de(Candidatos, E5),
        append([[EvP], E1, E2, E3, E4, E5], Es),
        Resultado = resultado(Outcome,
            [_{door:Puerta, from_epoch:T1, to_epoch:T2, basis:Base,
               card_records:Registros,
               unrecorded_crossing_mode:Modo,
               power_cuts:CortesJ,
               thermal_evidence:Termico,
               testimonies:Testimonios,
               inner_module:Interior,
               window_from_epoch:V1, window_to_epoch:V2,
               people_who_could_be_inside:Candidatos}],
            Es)
    ;   Resultado = resultado(undetermined,
            [_{reason:puerta_desconocida, door:Puerta}], [])
    ).

registro_ok(D) :- D.result == ok.

modo_sin_registro(_, _, false, _, sin_lector) :- !.
modo_sin_registro(A, B, _, _, palanca_emergencia) :-
    (A == 'EXT' ; B == 'EXT'), !.
modo_sin_registro(_, _, _, [_|_], desbloqueo_por_corte) :- !.
modo_sin_registro(_, _, _, [], bloqueada).

ventana([], T1, T2, T1, T2) :- !.
ventana(Termico, _, _, V1, V2) :-
    findall(I, ( member(D, Termico), get_dict(from_epoch, D, I) ), Is),
    min_list(Is, V1),
    findall(F, ( member(D, Termico), get_dict(to_epoch, D, F) ), Fs),
    max_list(Fs, V2).

% Caida brusca de la temperatura interior (>= 5 grados entre lecturas
% consecutivas) mientras el exterior varia menos de 2 grados.
indicio_termico(Caso, Modulo, T1, T2, Indicios) :-
    atom_concat('T-', Modulo, Sensor),
    caso_temperaturas(Caso, Ts),
    findall(T-temp(Ev, C), member(temperatura(Ev, Sensor, T, C), Ts), L0),
    keysort(L0, L),
    findall(_{sensor:Sensor, from_epoch:Ta, to_epoch:Tb,
              from_celsius:Ca, to_celsius:Cb, drop:Caida,
              exterior_change:CambioExt,
              evidence_ids:Evs},
        ( nextto(Ta-temp(Ea, Ca), Tb-temp(Eb, Cb), L),
          Ta =< T2, Tb >= T1,
          Caida is Ca - Cb, Caida >= 5,
          cambio_exterior(Caso, Ta, Tb, CambioExt, EvsExt),
          abs(CambioExt) < 2,
          append([Ea, Eb], EvsExt, Evs) ),
        Indicios).

cambio_exterior(Caso, Ta, Tb, Cambio, [Ea, Eb]) :-
    caso_temperaturas(Caso, Ts),
    memberchk(temperatura(Ea, 'T-EXT', Ta, Ca), Ts),
    memberchk(temperatura(Eb, 'T-EXT', Tb, Cb), Ts),
    !,
    Cambio is Cb - Ca.
cambio_exterior(_, _, _, 0, []).


contrastar_testimonios(Ctx, T1, T2, Resultado) :-
    ctx_caso(Ctx, Caso),
    afirmaciones(Caso, As0),
    include(afirmacion_en(T1, T2), As0, As),
    maplist(contrastar(Ctx), As, Evaluadas),
    findall(S, ( member(E, Evaluadas), S = E.status ), Ss),
    (   As == []
    ->  Outcome = undetermined
    ;   ( memberchk(contradicted, Ss) ; memberchk(time_discrepancy, Ss) )
    ->  Outcome = contradicted
    ;   memberchk(compatible, Ss)
    ->  Outcome = supported
    ;   Outcome = undetermined
    ),
    evidencias_de(Evaluadas, Es),
    Resultado = resultado(Outcome, Evaluadas, Es).

afirmacion_en(T1, T2, afirmacion(_, _, _, A1, A2, _)) :-
    (   integer(A1) -> A1 =< T2, A2 >= T1 ; true ).

contrastar(Ctx, A, D) :-
    afirmacion_json(A, Base),
    evaluar_afirmacion(Ctx, A, Estado, Detalle, EvsExtra),
    append(Base.evidence_ids, EvsExtra, Evs0),
    sort(Evs0, Evs),
    D = Base.put(_{status:Estado, check:Detalle, evidence_ids:Evs}).

evaluar_afirmacion(_, afirmacion(_, _, _, desconocido, _, _),
                   undetermined, time_unknown, []) :- !.

evaluar_afirmacion(Ctx, afirmacion(_, _, ubicacion(identidad(P, _, _), M),
                                   T1, _, _), Estado, Det, Evs) :-
    !,
    puede_estar(Ctx, P, M, T1, V),
    veredicto_json(V, S, Det, Evs),
    (   S == possible -> Estado = compatible
    ;   V = descartado(presencia_cero(_)) -> Estado = contradicted
    ;   Estado = contradicted_under_hypothesis
    ).
evaluar_afirmacion(Ctx, afirmacion(_, _, destino(identidad(P, _, _), M),
                                   T1, _, _), Estado, Det, Evs) :-
    !,
    Limite is T1 + 1800,
    (   between(0, 30, K), T is T1 + K * 60, T =< Limite,
        puede_estar(Ctx, P, M, T, V), V = posible(_, _)
    ->  veredicto_json(V, _, Det, Evs), Estado = compatible
    ;   Estado = contradicted_under_hypothesis,
        Det = _{reason:destino_inalcanzable_en_30_minutos}, Evs = []
    ).
evaluar_afirmacion(Ctx, afirmacion(_, _, corte_inicio, T, _, _),
                   Estado, Det, Evs) :-
    !,
    ctx_caso(Ctx, Caso),
    caso_cortes(Caso, Cortes),
    (   member(corte(I, F, _, Ev, _), Cortes), I =< T, T < F
    ->  Desfase is T - I,
        Evs = [Ev],
        Det = _{recorded_cut_epoch:I, delay_seconds:Desfase},
        (   Desfase =< 300 -> Estado = compatible
        ;   Estado = time_discrepancy
        )
    ;   member(corte(I, _, _, Ev, _), Cortes), I > T, I - T =< 300
    ->  Estado = compatible, Evs = [Ev],
        Det = _{recorded_cut_epoch:I}
    ;   Estado = contradicted, Evs = [],
        Det = _{reason:no_hay_corte_registrado_cerca}
    ).
evaluar_afirmacion(Ctx, afirmacion(_, _, corte_activo, T1, T2, _),
                   Estado, Det, Evs) :-
    !,
    ctx_caso(Ctx, Caso),
    caso_cortes(Caso, Cortes),
    (   member(corte(I, F, _, Ev, EvF), Cortes), I =< T2, F > T1
    ->  Estado = compatible,
        include(atom, [Ev, EvF], Evs0), exclude(==(sin_restablecimiento), Evs0, Evs),
        Det = _{recorded_cut_epoch:I, recorded_restore_epoch:F}
    ;   Estado = contradicted, Evs = [],
        Det = _{reason:no_hay_corte_en_ese_intervalo}
    ).
evaluar_afirmacion(Ctx, afirmacion(_, _, energia_restablecida, T, _, _),
                   Estado, Det, Evs) :-
    !,
    ctx_caso(Ctx, Caso),
    caso_cortes(Caso, Cortes),
    (   member(corte(_, F, _, _, EvF), Cortes), F =< T,
        \+ ( member(corte(I2, F2, _, _, _), Cortes), I2 =< T, T < F2 )
    ->  Estado = compatible, Evs = [EvF],
        Det = _{recorded_restore_epoch:F}
    ;   Estado = contradicted, Evs = [],
        Det = _{reason:energia_no_restablecida_en_ese_instante}
    ).
evaluar_afirmacion(Ctx, afirmacion(_, _, puerta_exterior_oida, T1, T2, _),
                   Estado, Det, Evs) :-
    !,
    ctx_caso(Ctx, Caso),
    puerta_caso(Caso, _, Interior, 'EXT', _, _),
    indicio_termico(Caso, Interior, T1, T2, Termico),
    (   Termico = [_|_]
    ->  Estado = compatible, evidencias_de(Termico, Evs),
        Det = _{corroborated_by:thermal_drop, thermal:Termico}
    ;   Estado = undetermined, Evs = [],
        Det = _{reason:sin_corroboracion_instrumental}
    ).
evaluar_afirmacion(Ctx, afirmacion(_, _, tarjeta_perdida(identidad(P, _, _)),
                                   T, _, _), undetermined, Det, Evs) :-
    !,
    ctx_caso(Ctx, Caso),
    caso_accesos(Caso, As),
    findall(_{evidence_id:Ev, door:Pu, at_epoch:Tu, result:R},
            ( member(acceso(Ev, P, Pu, _, _, Tu, R), As), Tu >= T ),
            Usos),
    evidencias_de(Usos, Evs),
    Det = _{reason:el_reporte_no_es_verificable_con_instrumentos,
            uses_after_report:Usos}.
evaluar_afirmacion(_, _, undetermined,
                   _{reason:sin_instrumento_que_lo_contraste}, []).

veredicto_json(posible(Camino, Anclas), possible,
               _{path:CJ, anchors:AJ}, Evs) :-
    camino_json(Camino, CJ, E1),
    anclas_json(Anclas, AJ, E2),
    append(E1, E2, Evs0), sort(Evs0, Evs).
veredicto_json(descartado(M), excluded, R, Es) :-
    motivo_json(M, R),
    get_dict(evidence_ids, R, Es).

motivo_json(presencia_cero(Ev),
            _{reason:presence_sensor_counted_zero, level:hard_evidence,
              evidence_ids:[Ev]}).
motivo_json(inalcanzable(Anclas),
            _{reason:unreachable_from_anchors, level:under_hypothesis,
              anchors:AJ, evidence_ids:Evs}) :-
    anclas_json(Anclas, AJ, Evs).

anclas_json(Anclas, AJ, Evs) :-
    exclude(==(ninguna), Anclas, Reales),
    maplist(ancla_json, Reales, AJ),
    evidencias_de(AJ, Evs).

ancla_json(ancla(T, cruce(D, H, Ev, P)),
           _{kind:card_crossing, at_epoch:T, door:P, from:D, to:H,
             evidence_ids:[Ev]}).
ancla_json(ancla(T, conjunto(Ms, Evs)),
           _{kind:presence_constraint, at_epoch:T, modules:Ms,
             evidence_ids:Evs}).

camino_json(Camino, CJ, Evs) :-
    maplist(paso_json, Camino, CJ),
    Evs = [].

paso_json(paso(P, M, V, S, Modo),
          _{door:P, from:M, to:V, start_epoch:S, mode:Modo}).

corte_json(corte(I, F, Af, Ev, EvF),
           _{from_epoch:I, to_epoch:F, affected:Af, evidence_ids:Evs}) :-
    (   EvF == sin_restablecimiento -> Evs = [Ev] ; Evs = [Ev, EvF] ).

afirmacion_json(afirmacion(Ev, Emisor, Tipo, T1, T2, Regla), D) :-
    identidad_json(Emisor, EJ),
    tipo_json(Tipo, TJ),
    tiempo_json(T1, T1J), tiempo_json(T2, T2J),
    D = _{evidence_id:Ev, speaker:EJ, claim:TJ, from_epoch:T1J,
          to_epoch:T2J, rule:Regla, evidence_ids:[Ev]}.

tiempo_json(desconocido, null) :- !.
tiempo_json(T, T).

identidad_json(identidad(T, G, M), _{card:T, match:G, reason:M}).
identidad_json(desconocida(E), _{label:E, match:unknown}).
identidad_json(ambigua(E, Ts), _{label:E, match:ambiguous, cards:Ts}).

tipo_json(ubicacion(S, M), _{type:location, subject:SJ, module:M}) :-
    identidad_json(S, SJ).
tipo_json(destino(S, M), _{type:destination, subject:SJ, module:M}) :-
    identidad_json(S, SJ).
tipo_json(tarjeta_perdida(S), _{type:card_reported_lost, subject:SJ}) :-
    identidad_json(S, SJ).
tipo_json(corte_inicio, _{type:power_went_out}).
tipo_json(corte_activo, _{type:without_power}).
tipo_json(energia_restablecida, _{type:power_restored}).
tipo_json(puerta_exterior_oida, _{type:exterior_door_heard}).
tipo_json(puerta_exterior_cerrada, _{type:exterior_door_seen_closed}).

evidencias_de(Dicts, Evs) :-
    findall(E, ( member(D, Dicts), is_dict(D),
                 get_dict(evidence_ids, D, L), member(E, L) ), Evs0),
    sort(Evs0, Evs).