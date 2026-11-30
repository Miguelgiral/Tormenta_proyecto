:- module(servidor, [main/0]).

:- use_module(library(http/json)).
:- use_module(library(readutil)).
:- use_module(library(error)).
:- use_module(library(time)).
:- use_module(library(lists)).
:- use_module(recorridos).
:- use_module(protocolo_temperaturas).
:- use_module(protocolo_forense).

:- initialization(main, main).

main :-
    configurar_stream(user_input),
    configurar_stream(user_output),
    ciclo.

configurar_stream(Stream) :-
    (   stream_property(Stream, tty(true))
    ->  true
    ;   set_stream(Stream, encoding(utf8))
    ).

ciclo :-
    read_line_to_string(user_input, Linea),
    (   Linea == end_of_file
    ->  true
    ;   procesar_linea(Linea, Respuesta),
        json_write_dict(user_output, Respuesta, [width(0)]),
        nl(user_output),
        flush_output(user_output),
        ciclo
    ).

procesar_linea(Linea, Respuesta) :-
    catch(
        atom_json_dict(Linea, Solicitud, [value_string_as(atom)]),
        _,
        Solicitud = json_invalido
    ),
    (   Solicitud == json_invalido
    ->  error_json('INVALID_JSON',
            'No se pudo interpretar el JSON.', Respuesta)
    ;   catch(
            (   once(atender(Solicitud, Respuesta))
            ->  true
            ;   throw(protocolo(
                    'INTERNAL_ERROR', 'La operacion no produjo respuesta.'))
            ),
            Excepcion,
            responder_excepcion(Solicitud, Excepcion, Respuesta)
        )
    ).

atender(Solicitud, Respuesta) :-
    must_be(dict, Solicitud),
    requerido(Solicitud, request_id, Id),
    texto_no_vacio(Id),
    requerido(Solicitud, protocol_version, Version),
    (   Version == 1
    ->  true
    ;   throw(protocolo(
            'UNSUPPORTED_VERSION', 'Version no soportada.'))
    ),
    requerido(Solicitud, operation, Operacion),
    texto_no_vacio(Operacion),
    ejecutar(Operacion, Solicitud, Payload),
    Respuesta = _{
        protocol_version:1,
        request_id:Id,
        status:ok,
        payload:Payload
    }.

ejecutar(ping, _, _{component:prolog, inference_version:'0.2.0'}) :-
    !.

ejecutar(evaluate_query, Solicitud, Payload) :-
    get_dict(payload, Solicitud, Datos),
    is_dict(Datos),
    get_dict(question, Datos, Pregunta),
    is_dict(Pregunta),
    get_dict(type, Pregunta, temperature_below),
    !,
    evaluar_temperatura(Datos, Payload).
    
ejecutar(evaluate_query, Solicitud, Payload) :-
    get_dict(payload, Solicitud, Datos),
    is_dict(Datos),
    get_dict(question, Datos, Pregunta),
    is_dict(Pregunta),
    get_dict(type, Pregunta, Tipo),
    pregunta_forense(Tipo),
    !,
    call_with_time_limit(4, evaluar_forense(Datos, Payload)).



ejecutar(evaluate_query, Solicitud, Payload) :-
    !,
    requerido(Solicitud, payload, Datos),
    requerido(Datos, query_id, Consulta),
    requerido(Datos, revision_id, Revision),
    requerido(Datos, view, Vista),
    maplist(texto_no_vacio, [Consulta, Revision, Vista]),
    validar(memberchk(Vista, [original, corrected]), 'Vista invalida.'),

    requerido(Datos, question, Pregunta),
    requerido(Pregunta, type, Tipo),
    validar(Tipo == route_possible, 'Tipo de pregunta no implementado.'),
    requerido(Pregunta, parameters, Parametros),
    requerido(Parametros, from, Desde),
    requerido(Parametros, to, Hasta),
    requerido(Parametros, available_seconds, Segundos),

    requerido(Datos, snapshot, Snapshot),
    requerido(Snapshot, topology_complete, Completa),
    validar(memberchk(Completa, [true, false]),
        'topology_complete debe ser booleano.'),
    requerido(Snapshot, doors, PuertasJSON),
    must_be(list, PuertasJSON),
    maplist(convertir_puerta, PuertasJSON, Puertas),
    validar_codigos(Puertas),

    call_with_time_limit(2,
        consultar_recorrido(
            estacion(Puertas), Desde, Hasta, Segundos, Resultado)),

    justificar(Resultado, Completa, PuertasJSON,
        Outcome, Findings, Evidencias),

    Payload = _{
        query_id:Consulta,
        revision_id:Revision,
        view:Vista,
        outcome:Outcome,
        findings:Findings,
        evidence_ids:Evidencias,
        assumptions:[
            'Cada conexion requiere 120 segundos.',
            'La revision y la vista identifican la instantanea recibida.',
            'La integridad del mapa completo la declara el proveedor.'
        ],
        limitations:[
            'No evalua permisos, energia ni identidad del portador.',
            'Una ruta fisica posible no demuestra que haya sido recorrida.'
        ],
        inference_version:'0.2.0'
    }.

ejecutar(_, _, _) :-
    throw(protocolo('UNKNOWN_OPERATION', 'Operacion desconocida.')).

convertir_puerta(Datos, puerta(Codigo, A, B, Lector)) :-
    requerido(Datos, code, Codigo),
    requerido(Datos, from, A),
    requerido(Datos, to, B),
    requerido(Datos, reader, Lector),
    requerido(Datos, evidence_id, Evidencia),
    maplist(texto_no_vacio, [Codigo, A, B, Evidencia]),
    validar(memberchk(Lector, [true, false]), 'Lector invalido.'),
    validar(A \== B, 'Una puerta debe conectar modulos distintos.'),
    validar_modulo(A),
    validar_modulo(B).

validar_modulo(Modulo) :-
    validar(
        memberchk(Modulo,
            ['COM','DOR','LAB-A','LAB-B','GEN','RAD','ALM','EXT']),
        'Modulo desconocido en una puerta.'
    ).

validar_codigos(Puertas) :-
    findall(Codigo, member(puerta(Codigo, _, _, _), Puertas), Codigos),
    sort(Codigos, Unicos),
    validar(same_length(Codigos, Unicos),
        'Los codigos de puerta no pueden repetirse.').

justificar(posible_fisicamente(Rutas), _, Puertas,
    supported, Findings, Evidencias) :-
    maplist(ruta_json(Puertas), Rutas, Findings),
    findall(Id,
        (
            member(ruta(_, Codigos, _), Rutas),
            member(Codigo, Codigos),
            evidencia_puerta(Puertas, Codigo, Id)
        ),
        Repetidas),
    sort(Repetidas, Evidencias).

justificar(imposible_fisicamente, true, Puertas,
    contradicted, [], Evidencias) :-
    findall(Id,
        (member(Puerta, Puertas), get_dict(evidence_id, Puerta, Id)),
        Repetidas),
    sort(Repetidas, Evidencias).

justificar(imposible_fisicamente, false, _,
    undetermined, [_{reason:topologia_incompleta}], []).

justificar(indeterminado(Motivo), _, _,
    undetermined, [_{reason:Motivo}], []).

ruta_json(Puertas, ruta(Modulos, Codigos, Duracion), _{
    modules:Modulos,
    doors:Codigos,
    duration_seconds:Duracion,
    evidence_ids:Evidencias
}) :-
    findall(Id,
        (
            member(Codigo, Codigos),
            evidencia_puerta(Puertas, Codigo, Id)
        ),
        Repetidas),
    sort(Repetidas, Evidencias).

evidencia_puerta(Puertas, Codigo, Id) :-
    member(Puerta, Puertas),
    get_dict(code, Puerta, Codigo),
    get_dict(evidence_id, Puerta, Id).

texto_no_vacio(Valor) :-
    must_be(atom, Valor),
    validar(Valor \== '', 'Un identificador o texto obligatorio esta vacio.').

validar(Condicion, Mensaje) :-
    (   call(Condicion)
    ->  true
    ;   throw(protocolo('INVALID_REQUEST', Mensaje))
    ).

requerido(Dict, Campo, Valor) :-
    must_be(dict, Dict),
    (   get_dict(Campo, Dict, Valor)
    ->  true
    ;   throw(protocolo('INVALID_REQUEST', 'Falta un campo obligatorio.'))
    ).

responder_excepcion(Solicitud, Excepcion, Respuesta) :-
    clasificar_error(Excepcion, Codigo, Mensaje),
    error_json(Codigo, Mensaje, Base),
    (   is_dict(Solicitud),
        get_dict(request_id, Solicitud, Id),
        atom(Id)
    ->  put_dict(request_id, Base, Id, Respuesta)
    ;   Respuesta = Base
    ).

clasificar_error(protocolo(Codigo, Mensaje), Codigo, Mensaje) :- !.
clasificar_error(time_limit_exceeded, 'TIMEOUT',
    'La consulta supero el tiempo permitido.') :- !.
clasificar_error(error(type_error(_, _), _), 'INVALID_REQUEST',
    'Un campo tiene un tipo incorrecto.') :- !.
clasificar_error(error(domain_error(_, _), _), 'INVALID_REQUEST',
    'Un campo contiene un valor invalido.') :- !.
clasificar_error(_, 'INTERNAL_ERROR',
    'No se pudo completar la operacion.').

error_json(Codigo, Mensaje, _{
    protocol_version:1,
    status:error,
    error:_{code:Codigo, message:Mensaje, retryable:false}
}).