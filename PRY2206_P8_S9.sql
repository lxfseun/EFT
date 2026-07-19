SET SERVEROUTPUT ON;

-- Caso 1.1



CREATE OR REPLACE FUNCTION FN_PTJE_EXPERIENCIA(
    p_numrun NUMBER
    ) RETURN NUMBER
    IS
    v_annos NUMBER;
    v_ptje NUMBER := 0;
    v_error VARCHAR2(250);
BEGIN

    SELECT TRUNC(MONTHS_BETWEEN
        (SYSDATE, 
            MIN(fecha_contrato)
            )/12
        )
    INTO v_annos
    FROM ANTECEDENTES_LABORALES
    WHERE numrun = p_numrun;

    SELECT ptje_experiencia
    INTO v_ptje
    FROM PTJE_ANNOS_EXPERIENCIA
    WHERE v_annos 
        BETWEEN rango_annos_ini 
        AND rango_annos_ter;

    RETURN ROUND(v_ptje);

EXCEPTION
    WHEN NO_DATA_FOUND THEN
        INSERT INTO ERROR_PROCESO(id_error,rutina_error,mensaje_error)
        VALUES(SEQ_ERROR.NEXTVAL,
               'FN_PTJE_EXPERIENCIA',
               'No existe informacion para RUN '||p_numrun);
        RETURN 0;

    WHEN OTHERS THEN
        v_error := SQLERRM;

        INSERT INTO ERROR_PROCESO(id_error,rutina_error,mensaje_error)
        VALUES(SEQ_ERROR.NEXTVAL,
               'FN_PTJE_EXPERIENCIA',
               v_error);

        RETURN 0;
END;
/


-- Caso 1.2

CREATE OR REPLACE FUNCTION FN_PTJE_PAIS(
    p_numrun NUMBER
    ) RETURN NUMBER
    IS
    v_cod_pais NUMBER;
    v_ptje NUMBER := 0;
    v_error VARCHAR2(250);
BEGIN

    SELECT i.cod_pais
    
    INTO v_cod_pais
    
    FROM POSTULACION_PASANTIA_PERFEC pp
    
    JOIN PASANTIA_PERFECCIONAMIENTO pa
        ON pp.cod_programa = pa.cod_programa
        
    JOIN INSTITUCION i
        ON pa.cod_inst = i.cod_inst
        
    WHERE pp.numrun = p_numrun;

    SELECT ptje_pais    
    INTO v_ptje
    FROM PTJE_PAIS_POSTULA
    WHERE cod_pais = v_cod_pais;

    RETURN ROUND(v_ptje);

EXCEPTION
    WHEN NO_DATA_FOUND THEN
        INSERT INTO ERROR_PROCESO(id_error,rutina_error,mensaje_error)
        VALUES(SEQ_ERROR.NEXTVAL,
               'FN_PTJE_PAIS',
               'No existe informacion de pais para RUN '||p_numrun);
        RETURN 0;

    WHEN OTHERS THEN
        v_error := SQLERRM;

        INSERT INTO ERROR_PROCESO(id_error,rutina_error,mensaje_error)
        VALUES(SEQ_ERROR.NEXTVAL,
               'FN_PTJE_PAIS',
               v_error);

        RETURN 0;
END;
/

-- Caso 1.3

CREATE OR REPLACE PACKAGE PKG_PTJE_EXTRA
IS
    g_ptje_extra NUMBER := 0;

    FUNCTION FN_CALC_PTJE_EXTRA(
        p_numrun NUMBER,
        p_porcentaje NUMBER,
        p_ptje_exp NUMBER,
        p_ptje_pais NUMBER
    ) RETURN NUMBER;

END PKG_PTJE_EXTRA;
/

CREATE OR REPLACE PACKAGE BODY PKG_PTJE_EXTRA
IS

    FUNCTION FN_CALC_PTJE_EXTRA(
        p_numrun NUMBER,
        p_porcentaje NUMBER,
        p_ptje_exp NUMBER,
        p_ptje_pais NUMBER
    ) RETURN NUMBER
    IS
        v_cantidad_est NUMBER;
        v_horas NUMBER;
        v_extra NUMBER := 0;
        v_error VARCHAR2(250);
    BEGIN

        SELECT COUNT(DISTINCT establecimiento),
               SUM(horas_semanales)
        INTO v_cantidad_est, v_horas
        FROM ANTECEDENTES_LABORALES
        WHERE numrun = p_numrun;

        IF v_cantidad_est > 1 AND v_horas > 30 THEN
            v_extra := ROUND((p_ptje_exp+p_ptje_pais) *
                             (p_porcentaje/100));
        END IF;

        g_ptje_extra := v_extra;

        RETURN v_extra;

    EXCEPTION
        WHEN OTHERS THEN

            v_error := SQLERRM;

            INSERT INTO ERROR_PROCESO(id_error,rutina_error,mensaje_error)
            VALUES(SEQ_ERROR.NEXTVAL,
                   'PKG_PTJE_EXTRA.FN_CALC_PTJE_EXTRA',
                   v_error);

            g_ptje_extra := 0;
            RETURN 0;
    END;

END PKG_PTJE_EXTRA;
/


-- trigger

CREATE OR REPLACE TRIGGER TRG_RESULTADO_POSTULACION
AFTER INSERT ON DETALLE_PUNTAJE_POSTULACION
FOR EACH ROW
DECLARE
    v_puntaje_final NUMBER;
BEGIN

    v_puntaje_final :=
        ROUND(:NEW.ptje_annos_exp +
              :NEW.ptje_pais_postula +
              :NEW.ptje_extra);

    INSERT INTO RESULTADO_POSTULACION(
        run_postulante,
        ptje_final_post,
        resultado_post
    )
    VALUES(
        :NEW.run_postulante,
        v_puntaje_final,
        CASE
            WHEN v_puntaje_final >= 2500
            THEN 'SELECCIONADO'
            ELSE 'NO SELECCIONADO'
        END
    );

END;
/


-- PROCEDIMIENTO PRINCIPAL

CREATE OR REPLACE PROCEDURE PRC_PROCESAR_POSTULANTES(
    p_porcentaje NUMBER
)
IS
    v_exp NUMBER;
    v_pais NUMBER;
    v_extra NUMBER;
    v_error VARCHAR2(250);

BEGIN

    EXECUTE IMMEDIATE
        'TRUNCATE TABLE DETALLE_PUNTAJE_POSTULACION';

    EXECUTE IMMEDIATE
        'TRUNCATE TABLE RESULTADO_POSTULACION';

    EXECUTE IMMEDIATE
        'TRUNCATE TABLE ERROR_PROCESO';


    FOR r IN
    (
        SELECT ap.numrun,
               ap.dvrun,
               
               INITCAP(
                    LOWER(
                    ap.pnombre || ' ' ||
                    NVL(ap.snombre,'') || ' ' ||
                    ap.apaterno || ' ' ||
                    ap.amaterno
                    )
                ) nombre
       
        FROM ANTECEDENTES_PERSONALES ap
        
        JOIN POSTULACION_PASANTIA_PERFEC pp
            ON ap.numrun = pp.numrun
            
        ORDER BY ap.numrun
        
    )
    LOOP

        v_exp := FN_PTJE_EXPERIENCIA(r.numrun);

        v_pais := FN_PTJE_PAIS(r.numrun);

        v_extra := PKG_PTJE_EXTRA.FN_CALC_PTJE_EXTRA(
                    r.numrun,
                    p_porcentaje,
                    v_exp,
                    v_pais);


        INSERT INTO DETALLE_PUNTAJE_POSTULACION(
            run_postulante,
            nombre_postulante,
            ptje_annos_exp,
            ptje_pais_postula,
            ptje_extra
        )
        VALUES(
            TO_CHAR(r.numrun,'FM09G999G999') ||'-'|| r.dvrun,
            r.nombre,
            ROUND(v_exp),
            ROUND(v_pais),
            ROUND(v_extra)
        );

    END LOOP;

    COMMIT;

EXCEPTION
    WHEN OTHERS THEN

        v_error := SQLERRM;

        INSERT INTO ERROR_PROCESO(
            id_error,
            rutina_error,
            mensaje_error
        )
        VALUES(
            SEQ_ERROR.NEXTVAL,
            'PRC_PROCESAR_POSTULANTES',
            v_error
        );

        COMMIT;

END;
/


-- Ejecución

EXEC PRC_PROCESAR_POSTULANTES(35);

-- Consultas
SELECT * FROM DETALLE_PUNTAJE_POSTULACION;
SELECT * FROM RESULTADO_POSTULACION;
SELECT * FROM ERROR_PROCESO;
