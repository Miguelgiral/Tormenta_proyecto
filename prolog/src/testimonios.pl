:- module(testimonios, [
    afirmaciones/2,
    tarjetas_reportadas_perdidas/2
]).

:- encoding(utf8).

:- use_module(caso).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(dcg/basics), []).


afirmaciones(Caso, Afirmaciones) :-
    caso_mensajes(Caso, Mensajes0),
    predsort(por_tiempo, Mensajes0, Mensajes),
    afirmaciones_en(Mensajes, Caso, none, [], Afirmaciones0),
    sort(Afirmaciones0, Afirmaciones).

por_tiempo(O, mensaje(Ev1, _, _, I1, _, _, _), mensaje(Ev2, _, _, I2, _, _, _)) :-
    clave_tiempo(I1, K1), clave_tiempo(I2, K2),
    compare(O, K1-Ev1, K2-Ev2).

clave_tiempo(desconocido, 0) :- !.
clave_tiempo(T, T).

afirmaciones_en([], _, _, Acc, Acc).
afirmaciones_en([M|Ms], Caso, Antecedente0, Acc0, Acc) :-
    M = mensaje(Ev, Fuente, Etiqueta, Ini, Fin, _, Texto),
    resolver_emisor(Caso, Fuente, Etiqueta, Emisor),
    oraciones(Texto, Oraciones),
    foldl(oracion(Caso, Ev, Emisor, Ini, Fin, Antecedente0),
          Oraciones, Acc0-none, Acc1-Mencion),
    (   Mencion == none
    ->  Antecedente = Antecedente0
    ;   Antecedente = Mencion
    ),
    afirmaciones_en(Ms, Caso, Antecedente, Acc1, Acc).


oraciones(Texto, Oraciones) :-
    split_string(Texto, ".?!;", " ¿¡", Partes),
    exclude(==(""), Partes, Oraciones).

% Un vocativo inicial ("Okafor, ...", "Doc, ...") nombra al destinatario,
% no al sujeto: se separa antes de buscar menciones.
sin_vocativo(Caso, Oracion, Resto) :-
    sub_string(Oracion, Antes, _, Despues, ","),
    !,
    sub_string(Oracion, 0, Antes, _, Primera),
    (   palabras(Primera, [Una]),
        persona_por_nombre(Caso, Una, _)
    ->  sub_string(Oracion, _, Despues, 0, Resto)
    ;   Resto = Oracion
    ).
sin_vocativo(_, Oracion, Oracion).

palabras(Texto, Palabras) :-
    string_lower(Texto, Minus),
    string_chars(Minus, Cs0),
    maplist(limpiar, Cs0, Cs),
    string_chars(Limpio, Cs),
    split_string(Limpio, " ", " ", Ss),
    exclude(==(""), Ss, Ss1),
    maplist(atom_string, Palabras, Ss1).

limpiar(C, L) :-
    (   sin_tilde(C, L0) -> L = L0
    ;   char_type(C, alnum) -> L = C
    ;   memberchk(C, ['-', '_']) -> L = C
    ;   L = ' '
    ).

sin_tilde('á', a). sin_tilde('é', e). sin_tilde('í', i).
sin_tilde('ó', o). sin_tilde('ú', u). sin_tilde('ü', u).


oracion(Caso, Ev, Emisor, Ini, Fin, Antecedente, Oracion,
        Acc0-Mencion0, Acc-Mencion) :-
    sin_vocativo(Caso, Oracion, SinVoc),
    palabras(SinVoc, Ps),
    menciones(Caso, Ps, Menciones0),
    exclude(es_emisor(Emisor), Menciones0, Menciones),
    findall(A, regla(Caso, Ev, Emisor, Ini, Fin, Antecedente,
                     Ps, Menciones, A), Nuevas),
    append(Acc0, Nuevas, Acc),
    (   Menciones = [Primera|_]
    ->  Mencion = Primera
    ;   Mencion = Mencion0
    ).

es_emisor(identidad(T, _, _), identidad(T, _, _)).

menciones(Caso, Ps, Menciones) :-
    findall(I, ( member(P, Ps),
                 \+ palabra_no_persona(P),
                 persona_por_nombre(Caso, P, I) ), Is),
    unicas(Is, Menciones).

% Palabras que coinciden con un cargo pero no designan personas aqui.
palabra_no_persona(radio).

unicas([], []).
unicas([identidad(T, G, M)|Is], [identidad(T, G, M)|Us]) :-
    exclude(misma_tarjeta(T), Is, Resto),
    unicas(Resto, Us).

misma_tarjeta(T, identidad(T, _, _)).

% R1. Autoubicacion: "aqui (en) radio", "escribo ... en el comedor".
regla(_, Ev, Emisor, Ini, Fin, _, Ps, _,
      afirmacion(Ev, Emisor, ubicacion(Emisor, M), Ini, Fin,
                 autoubicacion)) :-
    Emisor = identidad(_, _, _),
    (   append(_, [aqui|Resto], Ps),
        (   phrase(modulo(M), Resto, _)
        ;   phrase(([en], modulo(M)), Resto, _)
        )
    ;   primera_persona(Ps),
        append(_, [en|Resto], Ps),
        phrase(modulo(M), Resto, _)
    ),
    !.

% R2. Ubicacion de un tercero: "<persona> sigue en el B",
%     "La deje en generadores a la una y media" (clitico inicial).
regla(_, Ev, Emisor, Ini, Fin, Antecedente, Ps, Menciones,
      afirmacion(Ev, Emisor, ubicacion(Sujeto, M), T1, T2, Regla)) :-
    \+ primera_persona_sola(Ps),
    sujeto(Ps, Menciones, Antecedente, Sujeto, Regla),
    append(Antes, [en|Resto], Ps),
    \+ last(Antes, puerta),
    phrase(modulo(M), Resto, _),
    hora_referida(Ps, Ini, Fin, T1, T2),
    !.

% R3. Destino declarado: "Voy para dormitorios".
regla(_, Ev, Emisor, Ini, Fin, _, Ps, _,
      afirmacion(Ev, Emisor, destino(Emisor, M), Ini, Fin,
                 destino_declarado)) :-
    append(_, [voy, Prep|Resto], Ps),
    memberchk(Prep, [para, a, hacia]),
    phrase(modulo(M), Resto, _),
    !.

% R4. Energia.
regla(_, Ev, Emisor, Ini, Fin, _, Ps, _,
      afirmacion(Ev, Emisor, corte_inicio, Ini, Fin, corte_declarado)) :-
    (   append(_, [se, fue, la, luz|_], Ps)
    ;   append(_, [se, corto|_], Ps)
    ),
    !.
regla(_, Ev, Emisor, Ini, Fin, _, Ps, _,
      afirmacion(Ev, Emisor, corte_activo, Ini, Fin, sin_energia_declarada)) :-
    (   append(_, [sin, luz|_], Ps)
    ;   append(_, [sin, energia|_], Ps)
    ),
    !.
regla(_, Ev, Emisor, Ini, Fin, _, Ps, _,
      afirmacion(Ev, Emisor, energia_restablecida, Ini, Fin,
                 restablecimiento_declarado)) :-
    append(_, [volvio, la, X|_], Ps),
    memberchk(X, [energia, luz]),
    !.

% R5. Puerta exterior oida; "durante el corte" remite al corte vigente
%     o al ultimo corte iniciado antes del mensaje.
regla(Caso, Ev, Emisor, Ini, Fin, _, Ps, _,
      afirmacion(Ev, Emisor, puerta_exterior_oida, T1, T2, Regla)) :-
    append(_, [puerta, exterior|_], Ps),
    once(( member(V, [escuche, oi, escuchamos, oimos]), memberchk(V, Ps) )),
    (   once(( member(C, [corte, apagon]), memberchk(C, Ps) )),
        integer(Ini),
        ultimo_corte(Caso, Ini, T1, T2)
    ->  Regla = puerta_oida_durante_corte
    ;   T1 = Ini, T2 = Fin, Regla = puerta_oida
    ),
    !.

% R6. Puerta exterior observada cerrada.
regla(_, Ev, Emisor, Ini, Fin, _, Ps, _,
      afirmacion(Ev, Emisor, puerta_exterior_cerrada, Ini, Fin,
                 puerta_cerrada_observada)) :-
    append(_, [puerta, exterior, estaba, cerrada|_], Ps),
    !.

% R7. Tarjeta reportada perdida: "<persona> dice que perdio su tarjeta".
regla(_, Ev, Emisor, Ini, Fin, _, Ps, Menciones,
      afirmacion(Ev, Emisor, tarjeta_perdida(Sujeto), Ini, Fin,
                 tarjeta_perdida_reportada)) :-
    memberchk(perdio, Ps),
    memberchk(tarjeta, Ps),
    (   Menciones = [Sujeto|_]
    ->  true
    ;   Sujeto = Emisor
    ),
    !.

primera_persona(Ps) :-
    once(( member(V, [escribo, estoy, sigo, trabajo]), memberchk(V, Ps) )).

% "Sigo sin luz aqui en radio": la ubicacion es del emisor (R1).
primera_persona_sola(Ps) :-
    memberchk(aqui, Ps).

% Sujeto de la ubicacion de un tercero.
sujeto([la|_], [], Antecedente, Antecedente, ubicacion_por_clitico) :-
    Antecedente = identidad(_, _, _),
    !.
sujeto(_, [Sujeto|_], _, Sujeto, ubicacion_de_tercero).

hora_referida(Ps, Ini, Fin, T1, T2) :-
    (   integer(Ini),
        append(_, Resto, Ps),
        phrase(hora(H, Mi), Resto, _)
    ->  Dia is Ini - Ini mod 86400,
        T0 is Dia + H * 3600 + Mi * 60,
        (   T0 =< Ini -> T1 = T0 ; T1 is T0 - 43200 ),
        T2 is T1 + 60
    ;   T1 = Ini, T2 = Fin
    ).

ultimo_corte(Caso, T, Inicio, Fin) :-
    caso_cortes(Caso, Cortes),
    findall(I-F, ( member(corte(I, F, _, _, _), Cortes), I =< T ), Is),
    Is \== [],
    max_member(Inicio-Fin, Is).


modulo(M) --> articulo, nombre_modulo(M).
modulo('LAB-A') --> [el, a].
modulo('LAB-B') --> [el, b].

articulo --> [el].
articulo --> [la].
articulo --> [los].
articulo --> [las].
articulo --> [].

nombre_modulo('COM') --> [comedor].
nombre_modulo('DOR') --> [dormitorios].
nombre_modulo('DOR') --> [dormitorio].
nombre_modulo('LAB-A') --> [laboratorio, a].
nombre_modulo('LAB-A') --> ['lab-a'].
nombre_modulo('LAB-B') --> [laboratorio, b].
nombre_modulo('LAB-B') --> ['lab-b'].
nombre_modulo('GEN') --> [generadores].
nombre_modulo('GEN') --> [generador].
nombre_modulo('RAD') --> [radio].
nombre_modulo('ALM') --> [almacen].
nombre_modulo('EXT') --> [exterior].
nombre_modulo('EXT') --> [plataforma].

hora(1, Mi) --> [a, la, una], minutos(Mi).
hora(H, Mi) --> [a, las, W], { numero(W, H) }, minutos(Mi).

minutos(30) --> [y, media].
minutos(15) --> [y, cuarto].
minutos(0) --> [].

numero(dos, 2). numero(tres, 3). numero(cuatro, 4). numero(cinco, 5).
numero(seis, 6). numero(siete, 7). numero(ocho, 8). numero(nueve, 9).
numero(diez, 10). numero(once, 11). numero(doce, 12).


tarjetas_reportadas_perdidas(Caso, Reportes) :-
    afirmaciones(Caso, As),
    findall(reporte(T, Desde, Ev),
        ( member(afirmacion(Ev, _, tarjeta_perdida(identidad(T, _, _)),
                            Desde, _, _), As),
          integer(Desde) ),
        Reportes0),
    sort(Reportes0, Reportes).