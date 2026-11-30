
:- encoding(utf8).

:- use_module('../src/caso').
:- use_module('../src/movilidad').
:- use_module('../src/forense').
:- use_module('../src/protocolo_forense').
:- use_module(library(plunit)).
:- use_module(library(http/json)).
:- use_module(library(lists)).
:- use_module(library(apply)).

% Instantanea con los datos del anexo A, en el formato que envia Java.
instantanea(Snapshot) :-
    source_file(instantanea(_), Archivo),
    file_directory_name(Archivo, Dir),
    directory_file_path(Dir, 'instantanea_anexo.json', Ruta),
    setup_call_cleanup(
        open(Ruta, read, S, [encoding(utf8)]),
        json_read_dict(S, Snapshot, [value_string_as(atom)]),
        close(S)).

preguntar(Tipo, Parametros, Payload) :-
    instantanea(S),
    preguntar(S, Tipo, Parametros, Payload).

preguntar(Snapshot, Tipo, Parametros, Payload) :-
    evaluar_forense(_{query_id:prueba, revision_id:'integration:1',
                      view:original,
                      question:_{type:Tipo, parameters:Parametros},
                      snapshot:Snapshot}, Payload).

% Instantes UTC del 14/06/2041 usados en las pruebas.
t('00:00', 2254780800).
t('01:26:40', 2254786000).
t('01:30', 2254786200).
t('01:38:20', 2254786700).
t('01:39:47', 2254786787).
t('01:40', 2254786800).
t('01:48:20', 2254787300).
t('01:50', 2254787400).
t('02:00', 2254788000).
t('02:15', 2254788900).
t('02:20', 2254789200).
t('02:40:30', 2254790430).
t('03:00', 2254791600).

agregar_mensaje(S0, Hora, Emisor, Texto, S) :-
    t(Hora, T), Fin is T + 60,
    atom_concat('event:prueba:', Hora, Ev),
    E = _{evidence_id:Ev, type:radio_message, start:T, end:Fin,
          precision:minuto, speaker:Emisor, message:Texto},
    append(S0.events, [E], Es),
    S = S0.put(events, Es).

es_posible(D) :- get_dict(status, D, possible).

:- begin_tests(tarjeta_perdida).

test(lp04_solo_pudo_usarla_irene) :-
    t('00:00', A), t('03:00', B),
    preguntar(who_used_card, _{card:'LP-04', from_epoch:A, to_epoch:B}, P),
    assertion(P.outcome == supported),
    P.findings = [F],
    assertion(F.card_status.status == reported_lost),
    F.uses = [Uso],
    assertion(Uso.door == 'P7'),
    assertion(Uso.candidates == ['IV-07']),
    assertion(memberchk('event:presencia:01:30:GEN', P.evidence_ids)),
    assertion(memberchk('event:bitacora:2', P.evidence_ids)).

test(petrov_no_estaba_en_gen_al_usarse_su_tarjeta) :-
    t('01:39:47', T),
    preguntar(where_person, _{card:'LP-04', at_epoch:T}, P),
    P.findings = [F],
    assertion(\+ memberchk('GEN', F.possible_modules)).

:- end_tests(tarjeta_perdida).

:- begin_tests(acceso_denegado).

test(denegado_no_es_cruce) :-
    t('02:40:30', T),
    preguntar(where_person, _{card:'DV-02', at_epoch:T}, P),
    assertion(P.outcome == supported),
    P.findings = [F],
    assertion(F.possible_modules == ['LAB-B']),
    member(R, F.nearby_card_records), R.result == denegado,
    !,
    assertion(R.crossing == no_crossing_access_denied),
    assertion(memberchk(R.evidence_id, P.evidence_ids)).

test(uso_denegado_se_informa_sin_cruce) :-
    t('02:20', A), t('03:00', B),
    preguntar(who_used_card, _{card:'DV-02', from_epoch:A, to_epoch:B}, P),
    P.findings = [F],
    member(U, F.uses), U.result == denegado,
    !,
    assertion(U.crossing == no_crossing_access_denied),
    assertion(U.card_permission == not_authorized).

:- end_tests(acceso_denegado).

:- begin_tests(apagon).

test(durante_el_apagon_todo_modulo_es_alcanzable) :-
    t('02:00', T),
    preguntar(where_person, _{card:'AK-05', at_epoch:T}, P),
    assertion(P.outcome == undetermined),
    P.findings = [F],
    length(F.possible_modules, 8).

test(puerta_interna_desbloqueada_durante_corte) :-
    t('01:40', A), t('01:48:20', B),
    preguntar(door_opened, _{door:'P4', from_epoch:A, to_epoch:B}, P),
    P.findings = [F],
    assertion(F.unrecorded_crossing_mode == desbloqueo_por_corte),
    assertion(P.outcome == undetermined).

test(puerta_interna_bloqueada_con_energia) :-
    t('01:26:40', A), t('01:38:20', B),
    preguntar(door_opened, _{door:'P4', from_epoch:A, to_epoch:B}, P),
    assertion(P.outcome == contradicted).

test(ausencia_de_registros_no_es_ausencia) :-
    t('01:40', A), t('02:15', B),
    preguntar(who_in_module, _{module:'ALM', from_epoch:A, to_epoch:B}, P),
    P.findings = [F],
    include(es_posible, F.people, Posibles),
    assertion(Posibles \== []).

:- end_tests(apagon).

:- begin_tests(salida_exterior).

test(p8_abierta_sin_tarjeta) :-
    t('01:50', A), t('02:20', B),
    preguntar(door_opened, _{door:'P8', from_epoch:A, to_epoch:B}, P),
    assertion(P.outcome == supported),
    P.findings = [F],
    assertion(F.basis == indicio_termico),
    assertion(F.card_records == []),
    assertion(F.unrecorded_crossing_mode == palanca_emergencia),
    assertion(F.testimonies \== []).

:- end_tests(salida_exterior).

:- begin_tests(testimonios).

test(corte_anunciado_tarde) :-
    t('00:00', A), t('03:00', B),
    preguntar(testimony_check, _{from_epoch:A, to_epoch:B}, P),
    assertion(P.outcome == contradicted),
    member(F, P.findings), F.claim.type == power_went_out,
    !,
    assertion(F.status == time_discrepancy).

test(marta_confirma_a_irene_en_gen) :-
    t('00:00', A), t('03:00', B),
    preguntar(testimony_check, _{from_epoch:A, to_epoch:B}, P),
    member(F, P.findings),
    F.claim.type == location, F.claim.module == 'GEN',
    !,
    assertion(F.claim.subject.card == 'IV-07'),
    assertion(F.status == compatible).

test(testimonio_contradicho_por_sensor) :-
    instantanea(S0),
    agregar_mensaje(S0, '01:30', 'Marta Ruiz',
                    'Kimura sigue en el laboratorio a.', S),
    t('01:30', A), B is A + 60,
    preguntar(S, testimony_check, _{from_epoch:A, to_epoch:B}, P),
    member(F, P.findings), F.claim.type == location,
    F.claim.module == 'LAB-A',
    !,
    assertion(F.status == contradicted).

test(testimonio_contradicho_bajo_hipotesis) :-
    instantanea(S0),
    agregar_mensaje(S0, '01:30', 'Marta Ruiz',
                    'Estoy aquí en el comedor.', S),
    t('01:30', A), B is A + 60,
    preguntar(S, testimony_check, _{from_epoch:A, to_epoch:B}, P),
    member(F, P.findings), F.claim.module == 'COM',
    !,
    assertion(F.status == contradicted_under_hypothesis).

test(alias_luka_es_solo_posible) :-
    t('00:00', A), t('03:00', B),
    preguntar(testimony_check, _{from_epoch:A, to_epoch:B}, P),
    member(F, P.findings), F.claim.type == exterior_door_heard,
    !,
    assertion(F.speaker.match == posible).

:- end_tests(testimonios).

:- begin_tests(terminacion).

test(alcance_termina_en_el_anillo) :-
    instantanea(S), caso_desde_json(S, Caso),
    caso_modulos(Caso, Ms),
    findall(o(M, 0, 0), member(M, Ms), Os),
    call_with_time_limit(2, alcance(Caso, Os, 999999999999, Mapa)),
    length(Mapa, 8).

test(modulo_invalido, [throws(error(domain_error(modulo, 'XYZ'), _))]) :-
    preguntar(who_in_module, _{module:'XYZ', from_epoch:1, to_epoch:2}, _).

test(intervalo_invertido, [throws(error(domain_error(intervalo, _), _))]) :-
    preguntar(who_used_card, _{card:'LP-04', from_epoch:10, to_epoch:1}, _).

test(intervalo_demasiado_largo, [throws(error(domain_error(intervalo, _), _))]) :-
    preguntar(testimony_check, _{from_epoch:0, to_epoch:999999999}, _).

test(tipo_desconocido, [throws(error(domain_error(pregunta_forense, x), _))]) :-
    preguntar(x, _{}, _).

test(persona_desconocida_es_indeterminado) :-
    t('02:00', T),
    preguntar(where_person, _{card:'ZZ-99', at_epoch:T}, P),
    assertion(P.outcome == undetermined).

test(todas_las_evidencias_citadas_existen) :-
    instantanea(S),
    findall(E, ( member(X, S.doors), E = X.evidence_id
               ; member(X, S.personnel), E = X.evidence_id
               ; member(X, S.events), E = X.evidence_id ), Enviadas),
    t('00:00', A), t('03:00', B),
    forall(member(Tipo-Ps,
                  [ who_used_card-_{card:'LP-04', from_epoch:A, to_epoch:B},
                    door_opened-_{door:'P8', from_epoch:A, to_epoch:B},
                    testimony_check-_{from_epoch:A, to_epoch:B},
                    who_in_module-_{module:'GEN', from_epoch:A, to_epoch:B} ]),
           ( preguntar(S, Tipo, Ps, P),
             forall(member(E, P.evidence_ids),
                    assertion(memberchk(E, Enviadas))) )).

:- end_tests(terminacion).