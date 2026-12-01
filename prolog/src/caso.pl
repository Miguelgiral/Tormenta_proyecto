:- module(caso, [
    caso_desde_json/2,
    caso_puertas/2,
    caso_personas/2,
    caso_accesos/2,
    caso_presencias/2,
    caso_temperaturas/2,
    caso_mensajes/2,
    caso_cortes/2,
    caso_modulos/2,
    caso_modulos_con_sensor/2,
    persona_caso/4,
    puerta_caso/6,
    sin_energia/3,
    con_energia/3,
    cortes_en/4,
    proximo_corte/4,
    persona_por_nombre/3,
    resolver_emisor/4,
    infinito/1
]).

:- encoding(utf8).

:- use_module(library(error)).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(pairs)).

infinito(9999999999).

caso_desde_json(Snapshot, caso(Puertas, Personas, Accesos, Cortes,
                               Presencias, Temperaturas, Mensajes,
                               Avisos)) :-
    must_be(dict, Snapshot),
    lista(Snapshot, doors, PuertasJSON),
    lista(Snapshot, personnel, PersonasJSON),
    lista(Snapshot, events, EventosJSON),
    maplist(puerta_json, PuertasJSON, Puertas),
    maplist(persona_json, PersonasJSON, Personas),
    clasificar_eventos(EventosJSON, Accesos0, Energia, Presencias0,
                       Temperaturas0, Mensajes0, Avisos),
    sort(Accesos0, Accesos),
    sort(Presencias0, Presencias),
    sort(Temperaturas0, Temperaturas),
    sort(Mensajes0, Mensajes),
    construir_cortes(Energia, Cortes).

lista(Dict, Campo, Valor) :-
    (   get_dict(Campo, Dict, Valor)
    ->  must_be(list, Valor)
    ;   throw(error(domain_error(campo_obligatorio, Campo), caso))
    ).

campo(Dict, Campo, Valor) :-
    (   get_dict(Campo, Dict, Valor)
    ->  true
    ;   throw(error(domain_error(campo_obligatorio, Campo), caso))
    ).

puerta_json(D, puerta(Codigo, A, B, Lector, Ev)) :-
    campo(D, code, Codigo), campo(D, from, A), campo(D, to, B),
    campo(D, reader, Lector), campo(D, evidence_id, Ev),
    maplist(must_be(atom), [Codigo, A, B, Ev]),
    must_be(boolean, Lector).

persona_json(D, persona(Tarjeta, Nombre, Cargo, Accesos, Ev)) :-
    campo(D, card, Tarjeta), campo(D, name, Nombre),
    campo(D, role, Cargo), campo(D, accesses, Accesos),
    campo(D, evidence_id, Ev),
    maplist(must_be(atom), [Tarjeta, Nombre, Cargo, Ev]),
    must_be(list(atom), Accesos).

% Cada evento recibido se clasifica por su tipo.
% Un tipo desconocido no se descarta en silencio: queda como aviso.
clasificar_eventos([], [], [], [], [], [], []).
clasificar_eventos([E|Es], Ac, En, Pr, Te, Me, Av) :-
    campo(E, type, Tipo),
    campo(E, evidence_id, Ev),
    must_be(atom, Ev),
    clasificar_evento(Tipo, Ev, E, Ac, Ac1, En, En1, Pr, Pr1,
                      Te, Te1, Me, Me1, Av, Av1),
    clasificar_eventos(Es, Ac1, En1, Pr1, Te1, Me1, Av1).

clasificar_evento(card_access, Ev, E, [A|Ac], Ac, En, En, Pr, Pr,
                  Te, Te, Me, Me, Av, Av) :-
    !,
    campo(E, card, T), campo(E, door, P), campo(E, from, D),
    campo(E, to, H), campo(E, start, S), campo(E, result, R0),
    must_be(integer, S),
    resultado(R0, R),
    A = acceso(Ev, T, P, D, H, S, R).
clasificar_evento(power_cut, Ev, E, Ac, Ac, [corte(S, Af, Ev)|En], En,
                  Pr, Pr, Te, Te, Me, Me, Av, Av) :-
    !,
    campo(E, start, S), must_be(integer, S),
    campo(E, affected, Af), must_be(list(atom), Af).
clasificar_evento(power_restored, Ev, E, Ac, Ac,
                  [restablecido(S, Ev)|En], En,
                  Pr, Pr, Te, Te, Me, Me, Av, Av) :-
    !,
    campo(E, start, S), must_be(integer, S).
clasificar_evento(presence_reading, Ev, E, Ac, Ac, En, En,
                  [presencia(Ev, S, M, N)|Pr], Pr,
                  Te, Te, Me, Me, Av, Av) :-
    !,
    campo(E, start, S), campo(E, module, M), campo(E, people, N),
    must_be(integer, S), must_be(atom, M), must_be(nonneg, N).
clasificar_evento(temperature_reading, Ev, E, Ac, Ac, En, En, Pr, Pr,
                  [temperatura(Ev, Sn, S, C)|Te], Te,
                  Me, Me, Av, Av) :-
    !,
    campo(E, start, S), campo(E, sensor, Sn), campo(E, celsius, C),
    must_be(integer, S), must_be(atom, Sn), must_be(number, C).
clasificar_evento(radio_message, Ev, E, Ac, Ac, En, En, Pr, Pr, Te, Te,
                  [M|Me], Me, Av, Av) :-
    !,
    mensaje_json(radio, Ev, E, M).
clasificar_evento(logbook_entry, Ev, E, Ac, Ac, En, En, Pr, Pr, Te, Te,
                  [M|Me], Me, Av, Av) :-
    !,
    mensaje_json(bitacora, Ev, E, M).
clasificar_evento(Tipo, Ev, _, Ac, Ac, En, En, Pr, Pr, Te, Te, Me, Me,
                  [evento_no_utilizado(Ev, Tipo)|Av], Av).

resultado('OK', ok) :- !.
resultado(ok, ok) :- !.
resultado('DENEGADO', denegado) :- !.
resultado(denegado, denegado) :- !.
resultado(Valor, _) :-
    throw(error(domain_error(resultado_acceso, Valor), caso)).

mensaje_json(Fuente, Ev, E,
             mensaje(Ev, Fuente, Emisor, Inicio, Fin, Precision, Texto)) :-
    campo(E, message, Texto), must_be(atom, Texto),
    (   Fuente == radio
    ->  campo(E, speaker, Emisor), must_be(atom, Emisor)
    ;   Emisor = autor_bitacora
    ),
    campo(E, precision, Precision), must_be(atom, Precision),
    (   get_dict(start, E, Inicio0), integer(Inicio0),
        get_dict(end, E, Fin0), integer(Fin0)
    ->  Inicio = Inicio0, Fin = Fin0
    ;   get_dict(original_time, E, TextoHora), atom(TextoHora),
        hora_aproximada(TextoHora, E, Inicio1, Fin1)
    ->  Inicio = Inicio1, Fin = Fin1
    ;   Inicio = desconocido, Fin = desconocido
    ).

% Una hora "aprox" no tiene margen en la fuente.
% Aqui se adopta un margen explicito de diez minutos;
% el supuesto se informa en las respuestas que lo usan.
hora_aproximada(Texto, E, Inicio, Fin) :-
    get_dict(context_year, E, Anio), integer(Anio),
    split_string(Texto, " /:", " ", Partes0),
    exclude(==(""), Partes0, Partes),
    Partes = [D, Mo, H, Mi|_],
    maplist(number_string, [Dia, Mes, Hora, Minuto], [D, Mo, H, Mi]),
    date_time_stamp(date(Anio, Mes, Dia, Hora, Minuto, 0, 0, -, -), F),
    Centro is integer(F),
    Inicio is Centro - 600,
    Fin is Centro + 600.


construir_cortes(Energia, Cortes) :-
    findall(I-corte(I, Af, Ev), member(corte(I, Af, Ev), Energia), Ps),
    keysort(Ps, Ordenados),
    pairs_values(Ordenados, Cs),
    findall(T-Ev, member(restablecido(T, Ev), Energia), Rs0),
    keysort(Rs0, Rs),
    maplist(cerrar_corte(Rs), Cs, Cortes).

cerrar_corte(Rs, corte(I, Af, Ev), corte(I, F, Af, Ev, EvF)) :-
    (   member(T-EvR, Rs), T > I
    ->  F = T, EvF = EvR
    ;   infinito(F), EvF = sin_restablecimiento
    ).

sin_energia(Caso, Modulo, T) :-
    caso_cortes(Caso, Cortes),
    member(corte(I, F, Af, _, _), Cortes),
    I =< T, T < F,
    memberchk(Modulo, Af),
    !.

con_energia(Caso, Modulo, T) :-
    \+ sin_energia(Caso, Modulo, T).

% Cortes que afectan a un modulo y se solapan con [T1, T2].
cortes_en(Caso, Modulo, T1-T2, Cortes) :-
    caso_cortes(Caso, Todos),
    include(solapa(Modulo, T1, T2), Todos, Cortes).

solapa(Modulo, T1, T2, corte(I, F, Af, _, _)) :-
    memberchk(Modulo, Af), I =< T2, F > T1.

% Primer instante >= R en que alguno de los modulos queda sin energia.
proximo_corte(Caso, Modulos, R, S) :-
    caso_cortes(Caso, Cortes),
    findall(X,
        ( member(corte(I, F, Af, _, _), Cortes),
          member(M, Modulos), memberchk(M, Af),
          F > R,
          X is max(I, R)
        ),
        Xs),
    Xs \== [],
    min_list(Xs, S).


caso_puertas(caso(P, _, _, _, _, _, _, _), P).
caso_personas(caso(_, P, _, _, _, _, _, _), P).
caso_accesos(caso(_, _, A, _, _, _, _, _), A).
caso_cortes(caso(_, _, _, C, _, _, _, _), C).
caso_presencias(caso(_, _, _, _, P, _, _, _), P).
caso_temperaturas(caso(_, _, _, _, _, T, _, _), T).
caso_mensajes(caso(_, _, _, _, _, _, M, _), M).

caso_modulos(Caso, Modulos) :-
    caso_puertas(Caso, Puertas),
    findall(M, (member(puerta(_, A, B, _, _), Puertas),
                (M = A ; M = B)), Ms),
    sort(Ms, Modulos).

% Modulos con sensor de presencia: los que aparecen en las lecturas.
caso_modulos_con_sensor(Caso, Modulos) :-
    caso_presencias(Caso, Ps),
    findall(M, member(presencia(_, _, M, _), Ps), Ms),
    sort(Ms, Modulos).

persona_caso(Caso, Tarjeta, Nombre, Ev) :-
    caso_personas(Caso, Ps),
    member(persona(Tarjeta, Nombre, _, _, Ev), Ps).

puerta_caso(Caso, Codigo, A, B, Lector, Ev) :-
    caso_puertas(Caso, Ps),
    member(puerta(Codigo, A, B, Lector, Ev), Ps).


% Alias del expediente. Cada uno documenta su justificacion.
alias(luka, 'Lucas Petrov',
      'Luka es un posible hipocoristico de Lucas; no confirmado.').
alias(doctora, 'Irene Valcárcel',
      'El expediente llama "la doctora" a Irene Valcárcel.').
alias(doc, 'Daniel Vidal',
      'Abreviatura de doctor; el unico medico es Daniel Vidal.').

persona_por_nombre(Caso, Palabra, identidad(Tarjeta, Grado, Motivo)) :-
    normalizar_atomo(Palabra, Clave),
    caso_personas(Caso, Ps),
    findall(T, ( member(persona(T, Nombre, _, _, _), Ps),
                 palabras_de(Nombre, Pals),
                 memberchk(Clave, Pals) ), Coinciden),
    (   Coinciden = [Tarjeta]
    ->  Grado = exacta,
        Motivo = 'Nombre o apellido unico en personal.csv.'
    ;   findall(T, ( member(persona(T, _, Cargo, _, _), Ps),
                     palabras_de(Cargo, [Clave|_]) ), PorCargo),
        PorCargo = [Tarjeta]
    ->  Grado = exacta,
        Motivo = 'Cargo unico en personal.csv.'
    ;   alias(Clave, NombreAlias, Motivo),
        member(persona(Tarjeta, NombreAlias, _, _, _), Ps)
    ->  Grado = posible
    ).

% Emisor de un mensaje.
% La bitacora la escribe el jefe de estacion.
resolver_emisor(Caso, bitacora, _, identidad(T, exacta, M)) :-
    !,
    caso_personas(Caso, Ps),
    member(persona(T, _, Cargo, _, _), Ps),
    palabras_de(Cargo, [jefe|_]),
    !,
    M = 'La bitacora es del jefe de estacion.'.
resolver_emisor(Caso, radio, Etiqueta, Identidad) :-
    palabras_de(Etiqueta, Palabras),
    findall(I, ( member(P, Palabras),
                 persona_por_nombre(Caso, P, I) ), Is),
    findall(T, member(identidad(T, _, _), Is), Ts0),
    sort(Ts0, Ts),
    (   Ts = [T]
    ->  (   memberchk(identidad(T, exacta, M), Is)
        ->  Identidad = identidad(T, exacta, M)
        ;   memberchk(identidad(T, G, M), Is),
            Identidad = identidad(T, G, M)
        )
    ;   Ts = []
    ->  Identidad = desconocida(Etiqueta)
    ;   Identidad = ambigua(Etiqueta, Ts)
    ).

palabras_de(Texto, Palabras) :-
    normalizar_atomo(Texto, Normal),
    split_string(Normal, " ", " ", Ss),
    exclude(==(""), Ss, Ss1),
    maplist(atom_string, Palabras, Ss1).

normalizar_atomo(Texto, Normal) :-
    atom_string(Texto, S),
    string_lower(S, L),
    string_chars(L, Cs),
    maplist(sin_tilde, Cs, Cs1),
    string_chars(N, Cs1),
    atom_string(Normal, N).

sin_tilde('á', a) :- !.
sin_tilde('é', e) :- !.
sin_tilde('í', i) :- !.
sin_tilde('ó', o) :- !.
sin_tilde('ú', u) :- !.
sin_tilde('ü', u) :- !.
sin_tilde(C, C).