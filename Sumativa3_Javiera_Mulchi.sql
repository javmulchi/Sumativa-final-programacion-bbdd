/* =========================================================
   SUMATIVA SEMANA N°8
   ALUMNA: JAVIERA MULCHI
   ========================================================= */

SET SERVEROUTPUT ON;

------------------------------------------------------------
-- (0) SEQUENCE SQ_ERROR 
------------------------------------------------------------
BEGIN
  EXECUTE IMMEDIATE 'CREATE SEQUENCE sq_error START WITH 1 INCREMENT BY 1';
EXCEPTION
  WHEN OTHERS THEN
    IF SQLCODE != -955 THEN -- ORA-00955: name is already used by an existing object
      RAISE;
    END IF;
END;
/
------------------------------------------------------------
-- (1) TRIGGER 
------------------------------------------------------------

CREATE OR REPLACE TRIGGER trg_total_consumos
AFTER INSERT OR UPDATE OR DELETE ON consumo
FOR EACH ROW
DECLARE
  v_exists NUMBER;
BEGIN
  IF INSERTING THEN
    UPDATE total_consumos
       SET monto_consumos = NVL(monto_consumos,0) + NVL(:NEW.monto,0)
     WHERE id_huesped = :NEW.id_huesped;

    IF SQL%ROWCOUNT = 0 THEN
      INSERT INTO total_consumos (id_huesped, monto_consumos)
      VALUES (:NEW.id_huesped, NVL(:NEW.monto,0));
    END IF;

  ELSIF DELETING THEN
    UPDATE total_consumos
       SET monto_consumos = NVL(monto_consumos,0) - NVL(:OLD.monto,0)
     WHERE id_huesped = :OLD.id_huesped;

  ELSIF UPDATING THEN
    -- Si cambia el huésped, ajusta ambos
    IF NVL(:OLD.id_huesped,-1) <> NVL(:NEW.id_huesped,-1) THEN
      UPDATE total_consumos
         SET monto_consumos = NVL(monto_consumos,0) - NVL(:OLD.monto,0)
       WHERE id_huesped = :OLD.id_huesped;

      UPDATE total_consumos
         SET monto_consumos = NVL(monto_consumos,0) + NVL(:NEW.monto,0)
       WHERE id_huesped = :NEW.id_huesped;

      IF SQL%ROWCOUNT = 0 THEN
        INSERT INTO total_consumos (id_huesped, monto_consumos)
        VALUES (:NEW.id_huesped, NVL(:NEW.monto,0));
      END IF;

    ELSE
      UPDATE total_consumos
         SET monto_consumos = NVL(monto_consumos,0)
                            - NVL(:OLD.monto,0)
                            + NVL(:NEW.monto,0)
       WHERE id_huesped = :NEW.id_huesped;
    END IF;
  END IF;
END;
/
SHOW ERRORS;

------------------------------------------------------------
-- (1.1) BLOQUE ANÓNIMO DE PRUEBA 
------------------------------------------------------------
DECLARE
  v_new_id NUMBER;
BEGIN
  SELECT NVL(MAX(id_consumo),0) + 1 INTO v_new_id FROM consumo;

  INSERT INTO consumo (id_consumo, id_reserva, id_huesped, monto)
  VALUES (v_new_id, 1587, 340006, 150);

  DELETE FROM consumo WHERE id_consumo = 11473;

  UPDATE consumo SET monto = 95 WHERE id_consumo = 10688;

  COMMIT;
END;
/
------------------------------------------------------------
-- (2) PACKAGE 
------------------------------------------------------------

CREATE OR REPLACE PACKAGE pkg_tours IS
  g_tours_usd NUMBER := 0; -- optativo
  FUNCTION fn_tours_usd(p_id_huesped NUMBER) RETURN NUMBER;
END pkg_tours;
/
SHOW ERRORS;

CREATE OR REPLACE PACKAGE BODY pkg_tours IS
  FUNCTION fn_tours_usd(p_id_huesped NUMBER) RETURN NUMBER IS
    v_total NUMBER := 0;
  BEGIN
    SELECT NVL(SUM(t.valor_tour * NVL(ht.num_personas,1)), 0)
      INTO v_total
      FROM huesped_tour ht
      JOIN tour t ON t.id_tour = ht.id_tour
     WHERE ht.id_huesped = p_id_huesped;

    g_tours_usd := v_total;
    RETURN v_total;

  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      g_tours_usd := 0;
      RETURN 0;
    WHEN OTHERS THEN
      g_tours_usd := 0;
      RETURN 0;
  END fn_tours_usd;
END pkg_tours;
/
SHOW ERRORS;

------------------------------------------------------------
-- (3) FUNCIÓN 
------------------------------------------------------------

CREATE OR REPLACE FUNCTION fn_agencia_huesped(p_id_huesped NUMBER)
RETURN VARCHAR2
IS
  v_agencia VARCHAR2(40);
BEGIN
  SELECT a.nom_agencia
    INTO v_agencia
    FROM huesped h
    JOIN agencia a ON a.id_agencia = h.id_agencia
   WHERE h.id_huesped = p_id_huesped;

  RETURN v_agencia;

EXCEPTION
  WHEN OTHERS THEN
    INSERT INTO reg_errores (id_error, nomsubprograma, msg_error)
    VALUES (sq_error.NEXTVAL, 'FN_AGENCIA_HUESPED', SQLERRM);

    RETURN 'NO REGISTRA AGENCIA';
END;
/
SHOW ERRORS;

------------------------------------------------------------
-- (4) FUNCIÓN 
------------------------------------------------------------

CREATE OR REPLACE FUNCTION fn_consumos_usd(p_id_huesped NUMBER)
RETURN NUMBER
IS
  v_total NUMBER := 0;
BEGIN
  SELECT NVL(monto_consumos,0)
    INTO v_total
    FROM total_consumos
   WHERE id_huesped = p_id_huesped;

  RETURN NVL(v_total,0);

EXCEPTION
  WHEN NO_DATA_FOUND THEN
    RETURN 0;
  WHEN OTHERS THEN
    INSERT INTO reg_errores (id_error, nomsubprograma, msg_error)
    VALUES (sq_error.NEXTVAL, 'FN_CONSUMOS_USD', SQLERRM);
    RETURN 0;
END;
/
SHOW ERRORS;

------------------------------------------------------------
-- (5) FUNCIÓN AUX 
------------------------------------------------------------

CREATE OR REPLACE FUNCTION fn_pct_desc_tramo(p_monto_servicios_usd NUMBER)
RETURN NUMBER
IS
  v_pct NUMBER := 0;
BEGIN
  SELECT NVL(pct,0)
    INTO v_pct
    FROM tramos_consumos
   WHERE p_monto_servicios_usd BETWEEN NVL(vmin_tramo,0) AND NVL(vmax_tramo,999999999);

  RETURN NVL(v_pct,0);

EXCEPTION
  WHEN NO_DATA_FOUND THEN
    RETURN 0;
  WHEN OTHERS THEN
    RETURN 0;
END;
/
SHOW ERRORS;

------------------------------------------------------------
-- (6) PROCEDIMIENTO PRINCIPAL 
------------------------------------------------------------

CREATE OR REPLACE PROCEDURE sp_detalle_diario_huespedes(
  p_fecha_actual IN DATE,
  p_tc           IN NUMBER
)
IS
  CURSOR c_salidas IS
    SELECT r.id_huesped
      FROM reserva r
     WHERE TRUNC(r.ingreso + r.estadia) = TRUNC(p_fecha_actual);

  v_nombre               VARCHAR2(60);
  v_agencia              VARCHAR2(40);

  v_estadia              NUMBER;
  v_aloj_usd             NUMBER;
  v_consumos_usd          NUMBER;
  v_tours_usd            NUMBER;

  v_num_personas          NUMBER;
  v_cargo_personas_usd    NUMBER;

  v_subtotal_usd          NUMBER;
  v_pct_tramo             NUMBER;
  v_desc_consumos_usd     NUMBER;
  v_desc_agencia_usd      NUMBER;
  v_total_usd             NUMBER;

  -- a CLP (redondeado)
  v_aloj_clp              NUMBER;
  v_consumos_clp          NUMBER;
  v_tours_clp             NUMBER;
  v_subtotal_clp          NUMBER;
  v_desc_consumos_clp     NUMBER;
  v_desc_agencia_clp      NUMBER;
  v_total_clp             NUMBER;

BEGIN
  -- limpiar para permitir ejecución repetida
  DELETE FROM detalle_diario_huespedes;
  DELETE FROM reg_errores;
  COMMIT;

  FOR rec IN c_salidas LOOP

    -- nombre
    SELECT (h.nom_huesped || ' ' || h.appat_huesped || ' ' || h.apmat_huesped)
      INTO v_nombre
      FROM huesped h
     WHERE h.id_huesped = rec.id_huesped;

    -- agencia (con control)
    v_agencia := fn_agencia_huesped(rec.id_huesped);

    -- estadía (desde RESERVA)
    SELECT r.estadia
      INTO v_estadia
      FROM reserva r
     WHERE r.id_huesped = rec.id_huesped
       AND TRUNC(r.ingreso + r.estadia) = TRUNC(p_fecha_actual);

    -- alojamiento USD: suma habitaciones asociadas a reserva(s) de salida
    SELECT NVL(SUM((hab.valor_habitacion + hab.valor_minibar) * r.estadia),0)
      INTO v_aloj_usd
      FROM reserva r
      JOIN detalle_reserva dr ON dr.id_reserva = r.id_reserva
      JOIN habitacion hab     ON hab.id_habitacion = dr.id_habitacion
     WHERE r.id_huesped = rec.id_huesped
       AND TRUNC(r.ingreso + r.estadia) = TRUNC(p_fecha_actual);

    -- consumos USD
    v_consumos_usd := fn_consumos_usd(rec.id_huesped);

    -- tours USD (package)
    v_tours_usd := pkg_tours.fn_tours_usd(rec.id_huesped);

    -- personas (no existe en RESERVA, se toma desde HUESPED_TOUR)
    BEGIN
      SELECT NVL(MAX(NVL(num_personas,1)), 1)
        INTO v_num_personas
        FROM huesped_tour
       WHERE id_huesped = rec.id_huesped;
    EXCEPTION
      WHEN OTHERS THEN
        v_num_personas := 1;
    END;

    -- cargo personas (CLP 35000 c/u) convertido a USD para mantener cálculos en USD
    v_cargo_personas_usd := (35000 * v_num_personas) / p_tc;

    -- subtotal USD
    v_subtotal_usd := NVL(v_aloj_usd,0) + NVL(v_consumos_usd,0) + NVL(v_tours_usd,0) + NVL(v_cargo_personas_usd,0);

    -- % descuento por tramo (según consumos + tours)
    v_pct_tramo := fn_pct_desc_tramo(NVL(v_consumos_usd,0) + NVL(v_tours_usd,0));

    -- descuento consumos USD
    v_desc_consumos_usd := (NVL(v_consumos_usd,0) + NVL(v_tours_usd,0)) * (NVL(v_pct_tramo,0) / 100);

    -- descuento agencia USD
    IF v_agencia = 'Viajes Alberti' THEN
      v_desc_agencia_usd := v_subtotal_usd * 0.12;
    ELSE
      v_desc_agencia_usd := 0;
    END IF;

    -- total USD
    v_total_usd := v_subtotal_usd - v_desc_consumos_usd - v_desc_agencia_usd;

    -- conversión a CLP (redondeo a entero)
    v_aloj_clp          := ROUND(v_aloj_usd * p_tc);
    v_consumos_clp      := ROUND(v_consumos_usd * p_tc);
    v_tours_clp         := ROUND(v_tours_usd * p_tc);
    v_subtotal_clp      := ROUND(v_subtotal_usd * p_tc);
    v_desc_consumos_clp := ROUND(v_desc_consumos_usd * p_tc);
    v_desc_agencia_clp  := ROUND(v_desc_agencia_usd * p_tc);
    v_total_clp         := ROUND(v_total_usd * p_tc);

    -- guardar resultado
    INSERT INTO detalle_diario_huespedes(
      id_huesped, nombre, agencia,
      alojamiento, consumos, tours,
      subtotal_pago, descuento_consumos, descuentos_agencia, total
    )
    VALUES (
      rec.id_huesped, v_nombre, v_agencia,
      v_aloj_clp, v_consumos_clp, v_tours_clp,
      v_subtotal_clp, v_desc_consumos_clp, v_desc_agencia_clp, v_total_clp
    );

  END LOOP;

  COMMIT;
END;
/
SHOW ERRORS;

------------------------------------------------------------
-- (7) EJECUCIÓN DE PRUEBA  
------------------------------------------------------------
BEGIN
  sp_detalle_diario_huespedes(TO_DATE('18/08/2021','DD/MM/YYYY'), 915);
END;
/

-- Consultas para evidencia (video)
SELECT * FROM consumo ORDER BY id_consumo;
SELECT * FROM total_consumos ORDER BY id_huesped;
SELECT * FROM detalle_diario_huespedes ORDER BY id_huesped;
SELECT * FROM reg_errores ORDER BY id_error;