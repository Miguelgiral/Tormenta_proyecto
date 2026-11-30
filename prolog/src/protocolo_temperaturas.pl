:- module(protocolo_temperaturas, [
    evaluar_temperatura/2
]).

:- use_module(temperaturas).
:- use_module(library(error)).
:- use_module(library(lists)).

evaluar_temperatura(Datos, Payload) :-
    requerido(Datos, query_id, Consulta),
    requerido(Datos, revision_id, Revision),
    requerido(Datos, view, Vista),
    maplist(must_be(atom), [Consulta, Revision, Vista]),
    (   memberchk(Vista, [original, corrected])
    ->  true
    ;   throw(error(domain_error(vista, Vista), evaluar_temperatura/2))
    ),

    requerido(Datos, question, Pregunta),
    requerido(Pregunta, parameters, Parametros),
    requerido(Parametros, sensor, Sensor),
    requerido(Parametros, at_epoch, Instante),
    requerido(Parametros, threshold, Umbral),

    requerido(Datos, snapshot, Snapshot),
    requerido(Snapshot, readings, LecturasJSON),
    must_be(list, LecturasJSON),
    maplist(convertir_lectura, LecturasJSON, Lecturas),

    consultar_temperatura(
        Lecturas, Sensor, Instante, Umbral, Resultado
    ),

    convertir_resultado(
        Resultado, Sensor, Umbral, Outcome, Findings, Evidencias
    ),

    Payload = _{
        query_id:Consulta,
        revision_id:Revision,
        view:Vista,
        outcome:Outcome,
        findings:Findings,
        evidence_ids:Evidencias,
        assumptions:[
            'Se compara la ultima lectura disponible hasta el instante consultado.',
            'El umbral utiliza comparacion estricta: temperatura menor que umbral.',
            'Los tiempos recibidos son segundos POSIX en UTC.'
        ],
        limitations:[
            'La ultima lectura no demuestra una temperatura constante posterior.',
            'Lecturas simultaneas incompatibles conservan la incertidumbre.'
        ],
        inference_version:'0.3.0'
    }.

convertir_lectura(Datos, lectura(Id, Sensor, Instante, Celsius)) :-
    requerido(Datos, evidence_id, Id),
    requerido(Datos, sensor, Sensor),
    requerido(Datos, epoch, Instante),
    requerido(Datos, celsius, Celsius),
    must_be(atom, Id),
    must_be(atom, Sensor),
    must_be(integer, Instante),
    must_be(number, Celsius).

convertir_resultado(
    evaluacion(Outcome, Instante, Lecturas),
    Sensor, Umbral, Outcome,
    [_{sensor:Sensor, latest_epoch:Instante,
       threshold:Umbral, readings:Detalles}],
    Evidencias
) :-
    maplist(lectura_json, Lecturas, Detalles),
    findall(Id, member(lectura(Id, _, _, _), Lecturas), Repetidas),
    sort(Repetidas, Evidencias).

convertir_resultado(
    indeterminado(Motivo), _, _,
    undetermined, [_{reason:Motivo}], []
).

lectura_json(lectura(Id, Sensor, Instante, Celsius), _{
    evidence_id:Id,
    sensor:Sensor,
    epoch:Instante,
    celsius:Celsius
}).

requerido(Dict, Campo, Valor) :-
    must_be(dict, Dict),
    (   get_dict(Campo, Dict, Valor)
    ->  true
    ;   throw(error(
            domain_error(campo_obligatorio, Campo),
            evaluar_temperatura/2
        ))
    ).