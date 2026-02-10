/*------------------------------------------------------------
  PRY2206 - Programación de Bases de Datos
  Sumativa S5 - Aporte SBIF (Oracle Cloud / SQL Worksheet)
------------------------------------------------------------*/

--------------------------------------------------------------
-- 1) Limpieza de tablas destino
--------------------------------------------------------------
TRUNCATE TABLE DETALLE_APORTE_SBIF;
TRUNCATE TABLE RESUMEN_APORTE_SBIF;

--------------------------------------------------------------
-- 2) Proceso SBIF
--------------------------------------------------------------
DECLARE
  -- Parámetros
  v_periodo DATE := SYSDATE;
  v_anio    NUMBER := EXTRACT(YEAR FROM v_periodo);

  -- Tipos de transacción (VARRAY)
  TYPE t_tipos IS VARRAY(2) OF NUMBER;
  v_tipos t_tipos := t_tipos(102, 103);

  -- Control transaccional
  v_total  NUMBER := 0;
  v_ok     NUMBER := 0;

  -- Cálculo tramo
  v_pct    NUMBER := 0;
  v_aporte NUMBER := 0;

  -- Excepciones
  e_tramo_no_encontrado EXCEPTION;
  e_dup_val EXCEPTION;
  PRAGMA EXCEPTION_INIT(e_dup_val, -1); -- ORA-00001

  -- Cursor parametrizado: transacciones por tipo
  CURSOR c_trans(p_cod NUMBER) IS
    SELECT
      t.NRO_TARJETA,
      t.NRO_TRANSACCION,
      t.FECHA_TRANSACCION,
      t.MONTO_TRANSACCION,
      t.MONTO_TOTAL_TRANSACCION,
      t.COD_TPTRAN_TARJETA
    FROM TRANSACCION_TARJETA_CLIENTE t
    WHERE EXTRACT(YEAR FROM t.FECHA_TRANSACCION) = v_anio
      AND t.COD_TPTRAN_TARJETA = p_cod
    ORDER BY t.FECHA_TRANSACCION, t.NRO_TARJETA;

BEGIN
  ------------------------------------------------------------
  -- 2.1 Total esperado (commit/rollback controlado)
  ------------------------------------------------------------
  SELECT COUNT(*)
    INTO v_total
  FROM TRANSACCION_TARJETA_CLIENTE t
  WHERE EXTRACT(YEAR FROM t.FECHA_TRANSACCION) = v_anio
    AND t.COD_TPTRAN_TARJETA IN (v_tipos(1), v_tipos(2));

  ------------------------------------------------------------
  -- 2.2 Generación DETALLE
  ------------------------------------------------------------
  FOR i IN 1..v_tipos.COUNT LOOP
    FOR tr IN c_trans(v_tipos(i)) LOOP
      BEGIN
        -- Buscar % aporte SBIF según tramo
        BEGIN
          SELECT PORC_APORTE_SBIF
            INTO v_pct
          FROM TRAMO_APORTE_SBIF
          WHERE tr.MONTO_TOTAL_TRANSACCION BETWEEN TRAMO_INF_AV_SAV AND TRAMO_SUP_AV_SAV;
        EXCEPTION
          WHEN NO_DATA_FOUND THEN
            RAISE e_tramo_no_encontrado;
        END;

        -- Cálculo aporte
        v_aporte := ROUND(tr.MONTO_TOTAL_TRANSACCION * v_pct / 100);

        -- Insert detalle
        INSERT INTO DETALLE_APORTE_SBIF
          (NUMRUN, DVRUN, NRO_TARJETA, NRO_TRANSACCION, FECHA_TRANSACCION, TIPO_TRANSACCION, MONTO_TRANSACCION, APORTE_SBIF)
        VALUES
          (0, '0',
           tr.NRO_TARJETA,
           tr.NRO_TRANSACCION,
           tr.FECHA_TRANSACCION,
           CASE
             WHEN tr.COD_TPTRAN_TARJETA = 102 THEN 'AVANCE EN EFECTIVO'
             WHEN tr.COD_TPTRAN_TARJETA = 103 THEN 'SUPER AVANCE EN EFECTIVO'
             ELSE 'OTRO'
           END,
           tr.MONTO_TRANSACCION,
           v_aporte);

        v_ok := v_ok + 1;

      EXCEPTION
        WHEN e_tramo_no_encontrado THEN NULL;
        WHEN e_dup_val THEN NULL;
        WHEN OTHERS THEN NULL;
      END;
    END LOOP;
  END LOOP;

  ------------------------------------------------------------
  -- 2.3 Generación RESUMEN (desde DETALLE)
  ------------------------------------------------------------
  INSERT INTO RESUMEN_APORTE_SBIF
    (MES_ANNO, TIPO_TRANSACCION, MONTO_TOTAL_TRANSACCIONES, APORTE_TOTAL_ABIF)
  SELECT
    TO_CHAR(FECHA_TRANSACCION, 'MMYYYY') AS MES_ANNO,
    TIPO_TRANSACCION,
    SUM(MONTO_TRANSACCION) AS MONTO_TOTAL_TRANSACCIONES,
    SUM(APORTE_SBIF) AS APORTE_TOTAL_ABIF
  FROM DETALLE_APORTE_SBIF
  GROUP BY TO_CHAR(FECHA_TRANSACCION, 'MMYYYY'), TIPO_TRANSACCION
  ORDER BY TO_CHAR(FECHA_TRANSACCION, 'MMYYYY'), TIPO_TRANSACCION;

  ------------------------------------------------------------
  -- 2.4 Confirmación
  ------------------------------------------------------------
  IF v_ok = v_total THEN
    COMMIT;
  ELSE
    ROLLBACK;
  END IF;

END;
/

--------------------------------------------------------------
-- 3) Post-ejecución / Evidencias
--------------------------------------------------------------

-- 3.1 Insumos (para evidencia)
SELECT COUNT(*) AS trans_rows
FROM TRANSACCION_TARJETA_CLIENTE;

SELECT COUNT(*) AS tramos_rows
FROM TRAMO_APORTE_SBIF;

-- 3.2 Salida DETALLE (Captura 4)
SELECT COUNT(*) AS detalle_rows
FROM DETALLE_APORTE_SBIF;

SELECT *
FROM DETALLE_APORTE_SBIF
ORDER BY FECHA_TRANSACCION, NRO_TARJETA;

-- 3.3 Salida RESUMEN (Captura 5)
SELECT COUNT(*) AS resumen_rows
FROM RESUMEN_APORTE_SBIF;

SELECT *
FROM RESUMEN_APORTE_SBIF
ORDER BY MES_ANNO, TIPO_TRANSACCION;
