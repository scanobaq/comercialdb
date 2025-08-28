/*
================================================================================
  Proyecto : Modelo de Registro de Comerciantes y Establecimientos (SQL Server)
  Archivo  : create_database.sql
  Autor    : Esneider Cano Baquero
================================================================================
*/
SET NOCOUNT ON; 
SET XACT_ABORT ON; 
GO

/* ============================
   ESQUEMA
============================ */
IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = 'reg')
    EXEC('CREATE SCHEMA reg');
GO

/* ============================
   LIMPIEZA PARA REEJECUCIÓN
============================ */
IF OBJECT_ID('reg.v_ComercianteResumen', 'V') IS NOT NULL DROP VIEW reg.v_ComercianteResumen; -- legado
GO
IF OBJECT_ID('reg.usp_GetEstadosComerciante', 'P') IS NOT NULL DROP PROCEDURE reg.usp_GetEstadosComerciante;
IF OBJECT_ID('reg.usp_GetMunicipios', 'P') IS NOT NULL DROP PROCEDURE reg.usp_GetMunicipios;
IF OBJECT_ID('reg.usp_GetComerciantesActivos', 'P') IS NOT NULL DROP PROCEDURE reg.usp_GetComerciantesActivos;
IF OBJECT_ID('reg.usp_SetCurrentUserContext', 'P') IS NOT NULL DROP PROCEDURE reg.usp_SetCurrentUserContext;
IF OBJECT_ID('reg.usp_UpdateEstablecimiento', 'P') IS NOT NULL DROP PROCEDURE reg.usp_UpdateEstablecimiento;
IF OBJECT_ID('reg.usp_CreateEstablecimiento', 'P') IS NOT NULL DROP PROCEDURE reg.usp_CreateEstablecimiento;
IF OBJECT_ID('reg.usp_UpdateComerciante', 'P') IS NOT NULL DROP PROCEDURE reg.usp_UpdateComerciante;
IF OBJECT_ID('reg.usp_CreateComerciante', 'P') IS NOT NULL DROP PROCEDURE reg.usp_CreateComerciante;
IF OBJECT_ID('reg.ufn_ComercianteStats', 'IF') IS NOT NULL DROP FUNCTION reg.ufn_ComercianteStats;
GO
IF OBJECT_ID('reg.TR_Comerciante_Audit', 'TR') IS NOT NULL DROP TRIGGER reg.TR_Comerciante_Audit;
IF OBJECT_ID('reg.TR_Establecimiento_Audit', 'TR') IS NOT NULL DROP TRIGGER reg.TR_Establecimiento_Audit;
GO
IF OBJECT_ID('reg.Establecimiento', 'U') IS NOT NULL DROP TABLE reg.Establecimiento;
IF OBJECT_ID('reg.Comerciante', 'U') IS NOT NULL DROP TABLE reg.Comerciante;
IF OBJECT_ID('reg.EstadoComerciante', 'U') IS NOT NULL DROP TABLE reg.EstadoComerciante;
IF OBJECT_ID('reg.Municipio', 'U') IS NOT NULL DROP TABLE reg.Municipio;
IF OBJECT_ID('reg.Usuario', 'U') IS NOT NULL DROP TABLE reg.Usuario;
GO

/* ============================
   DDL: TABLAS (IDs con IDENTITY)
============================ */
-- Usuario: Nombre, Correo, PasswordHash, Rol (Administrador|Auxiliar de Registro)
CREATE TABLE reg.Usuario (
    UsuarioId        INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Usuario PRIMARY KEY CLUSTERED,
    Nombre           NVARCHAR(150) NOT NULL,
    Correo           NVARCHAR(256) NOT NULL,
    PasswordHash     VARBINARY(64) NOT NULL, -- almacenar hash seguro (app layer)
    Rol              VARCHAR(30) NOT NULL,
    Activo           BIT NOT NULL CONSTRAINT DF_Usuario_Activo DEFAULT 1,
    CreadoUtc        DATETIME2(3) NOT NULL CONSTRAINT DF_Usuario_CreadoUtc DEFAULT SYSUTCDATETIME(),
    CONSTRAINT UQ_Usuario_Correo UNIQUE (Correo),
    CONSTRAINT CK_Usuario_Rol CHECK (Rol IN ('Administrador', 'Auxiliar'))
);
GO

-- Catálogo de Municipios (normalización)
CREATE TABLE reg.Municipio (
    MunicipioId INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Municipio PRIMARY KEY CLUSTERED,
    Nombre      NVARCHAR(120) NOT NULL,
    CONSTRAINT UQ_Municipio_Nombre UNIQUE (Nombre)
);
GO

-- Catalogo de estados de comerciante: Activo, Inactivo
CREATE TABLE reg.EstadoComerciante (
    EstadoId INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_EstadoComerciante PRIMARY KEY CLUSTERED,
    Nombre   NVARCHAR(50) NOT NULL,
    CONSTRAINT UQ_EstadoComerciante_Nombre UNIQUE (Nombre)
);
GO

-- Comerciante + Auditoría por trigger (usa FK a Municipio y EstadoComerciante)
CREATE TABLE reg.Comerciante (
    ComercianteId            INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Comerciante PRIMARY KEY CLUSTERED,
    NombreORazonSocial       NVARCHAR(200) NOT NULL,
    MunicipioId              INT NOT NULL,
    EstadoId                 INT NOT NULL CONSTRAINT DF_Comerciante_EstadoId DEFAULT 1, -- 1 = Activo
    Telefono                 NVARCHAR(30)  NULL,
    Correo                   NVARCHAR(256) NULL,
    FechaRegistroUtc         DATETIME2(3)  NOT NULL CONSTRAINT DF_Comerciante_FechaRegistro DEFAULT SYSUTCDATETIME(),
    -- Auditoría (se actualiza por trigger)
    FechaActualizacionUtc    DATETIME2(3)  NOT NULL CONSTRAINT DF_Comerciante_FechaActualizacion DEFAULT SYSUTCDATETIME(),
    UsuarioActualizacionId   INT NOT NULL CONSTRAINT DF_Comerciante_UsuarioActualizacion DEFAULT 1,
    CONSTRAINT FK_Comerciante_UsuarioActualizacion FOREIGN KEY (UsuarioActualizacionId) REFERENCES reg.Usuario(UsuarioId),
    CONSTRAINT FK_Comerciante_Municipio FOREIGN KEY (MunicipioId) REFERENCES reg.Municipio(MunicipioId),
    CONSTRAINT FK_Comerciante_EstadoComerciante FOREIGN KEY (EstadoId) REFERENCES reg.EstadoComerciante(EstadoId)
);
GO

-- Establecimiento + Auditoría por trigger
CREATE TABLE reg.Establecimiento (
    EstablecimientoId        INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Establecimiento PRIMARY KEY CLUSTERED,
    ComercianteId            INT NOT NULL,
    NombreEstablecimiento    NVARCHAR(200) NOT NULL,
    Ingresos                 DECIMAL(14,2) NOT NULL CONSTRAINT DF_Establecimiento_Ingresos DEFAULT 0,
    NumeroEmpleados          INT NOT NULL CONSTRAINT DF_Establecimiento_NumeroEmpleados DEFAULT 0,
    -- Auditoría (se actualiza por trigger)
    FechaActualizacionUtc    DATETIME2(3) NOT NULL CONSTRAINT DF_Establecimiento_FechaActualizacion DEFAULT SYSUTCDATETIME(),
    UsuarioActualizacionId   INT NOT NULL CONSTRAINT DF_Establecimiento_UsuarioActualizacion DEFAULT 1,
    CONSTRAINT FK_Establecimiento_Comerciante FOREIGN KEY (ComercianteId) REFERENCES reg.Comerciante(ComercianteId),
    CONSTRAINT FK_Establecimiento_UsuarioActualizacion FOREIGN KEY (UsuarioActualizacionId) REFERENCES reg.Usuario(UsuarioId),
    CONSTRAINT CK_Establecimiento_Ingresos CHECK (Ingresos >= 0),
    CONSTRAINT CK_Establecimiento_NumEmpl CHECK (NumeroEmpleados >= 0)
);
GO

/* ============================
   ÍNDICES RECOMENDADOS
============================ */
CREATE UNIQUE NONCLUSTERED INDEX IX_Usuario_Correo ON reg.Usuario(Correo) INCLUDE (Nombre, Rol, Activo);
GO
CREATE NONCLUSTERED INDEX IX_Usuario_Rol ON reg.Usuario(Rol) INCLUDE (Activo);
GO
CREATE UNIQUE NONCLUSTERED INDEX IX_Municipio_Nombre ON reg.Municipio(Nombre);
GO
CREATE UNIQUE NONCLUSTERED INDEX IX_EstadoComerciante_Nombre ON reg.EstadoComerciante(Nombre);
GO
CREATE UNIQUE NONCLUSTERED INDEX IX_Comerciante_Correo ON reg.Comerciante(Correo) WHERE Correo IS NOT NULL;
GO
CREATE NONCLUSTERED INDEX IX_Comerciante_MunicipioId ON reg.Comerciante(MunicipioId) INCLUDE (EstadoId, NombreORazonSocial);
GO
CREATE NONCLUSTERED INDEX IX_Comerciante_EstadoId ON reg.Comerciante(EstadoId) INCLUDE (MunicipioId, NombreORazonSocial);
GO
CREATE NONCLUSTERED INDEX IX_Establecimiento_Comerciante ON reg.Establecimiento(ComercianteId) INCLUDE (NombreEstablecimiento, Ingresos, NumeroEmpleados);
GO
CREATE NONCLUSTERED INDEX IX_Establecimiento_Nombre ON reg.Establecimiento(NombreEstablecimiento) INCLUDE (ComercianteId);
GO

/* ============================
   VALIDACIONES ADICIONALES
============================ */
ALTER TABLE reg.Comerciante WITH NOCHECK
    ADD CONSTRAINT CK_Comerciante_Correo_Forma CHECK (Correo IS NULL OR Correo LIKE '%@%.%');
GO
ALTER TABLE reg.Usuario WITH CHECK
    ADD CONSTRAINT CK_Usuario_Correo_Forma CHECK (Correo LIKE '%@%.%');
GO

/* ============================
   RETO 02: AUDITORÍA POR TRIGGERS
   - Usa SESSION_CONTEXT('UsuarioId') para obtener el usuario ejecutor.
   - Si no existe contexto, usa el valor existente (insertado) o 1.
============================ */
CREATE OR ALTER PROCEDURE reg.usp_SetCurrentUserContext @UsuarioId INT AS
BEGIN
    -- Llame a este SP al iniciar sesión desde la app para establecer el usuario en la sesión de SQL.
    EXEC sys.sp_set_session_context @key = N'UsuarioId', @value = @UsuarioId, @read_only = 0;
END
GO

CREATE TRIGGER reg.TR_Comerciante_Audit ON reg.Comerciante
AFTER INSERT, UPDATE AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @UsuarioSesion INT = TRY_CAST(SESSION_CONTEXT(N'UsuarioId') AS INT);

    UPDATE c
      SET c.FechaActualizacionUtc = SYSUTCDATETIME(),
          c.UsuarioActualizacionId = ISNULL(@UsuarioSesion, c.UsuarioActualizacionId)
    FROM reg.Comerciante c
    INNER JOIN inserted i ON i.ComercianteId = c.ComercianteId;
END
GO

CREATE TRIGGER reg.TR_Establecimiento_Audit ON reg.Establecimiento
AFTER INSERT, UPDATE AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @UsuarioSesion INT = TRY_CAST(SESSION_CONTEXT(N'UsuarioId') AS INT);

    UPDATE e
      SET e.FechaActualizacionUtc = SYSUTCDATETIME(),
          e.UsuarioActualizacionId = ISNULL(@UsuarioSesion, e.UsuarioActualizacionId)
    FROM reg.Establecimiento e
    INNER JOIN inserted i ON i.EstablecimientoId = e.EstablecimientoId;
END
GO

/* ============================
   CRUD BÁSICO (normalizado con MunicipioId y EstadoId)
============================ */
CREATE PROCEDURE reg.usp_CreateComerciante
    @NombreORazonSocial NVARCHAR(200),
    @MunicipioId        INT,
    @EstadoId           INT = 1, -- Default: Activo
    @Telefono           NVARCHAR(30) = NULL,
    @Correo             NVARCHAR(256) = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF NOT EXISTS (SELECT 1 FROM reg.Municipio WHERE MunicipioId = @MunicipioId)
        THROW 51002, 'Municipio inexistente.', 1;
    IF NOT EXISTS (SELECT 1 FROM reg.EstadoComerciante WHERE EstadoId = @EstadoId)
        THROW 51004, 'Estado inexistente.', 1;

    INSERT INTO reg.Comerciante (NombreORazonSocial, MunicipioId, EstadoId, Telefono, Correo)
    VALUES (@NombreORazonSocial, @MunicipioId, @EstadoId, @Telefono, @Correo);
END
GO

CREATE PROCEDURE reg.usp_UpdateComerciante
    @ComercianteId      INT,
    @NombreORazonSocial NVARCHAR(200),
    @MunicipioId        INT,
    @EstadoId           INT,
    @Telefono           NVARCHAR(30) = NULL,
    @Correo             NVARCHAR(256) = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF NOT EXISTS (SELECT 1 FROM reg.Municipio WHERE MunicipioId = @MunicipioId)
        THROW 51003, 'Municipio inexistente.', 1;
    IF NOT EXISTS (SELECT 1 FROM reg.EstadoComerciante WHERE EstadoId = @EstadoId)
        THROW 51005, 'Estado inexistente.', 1;

    UPDATE reg.Comerciante
    SET NombreORazonSocial = @NombreORazonSocial,
        MunicipioId        = @MunicipioId,
        EstadoId           = @EstadoId,
        Telefono           = @Telefono,
        Correo             = @Correo
    WHERE ComercianteId = @ComercianteId;
    IF @@ROWCOUNT = 0 THROW 51010, 'Comerciante no encontrado.', 1;
END
GO

CREATE PROCEDURE reg.usp_CreateEstablecimiento
    @ComercianteId         INT,
    @NombreEstablecimiento NVARCHAR(200),
    @Ingresos              DECIMAL(14,2),
    @NumeroEmpleados       INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    INSERT INTO reg.Establecimiento (ComercianteId, NombreEstablecimiento, Ingresos, NumeroEmpleados)
    VALUES (@ComercianteId, @NombreEstablecimiento, @Ingresos, @NumeroEmpleados);
END
GO

CREATE PROCEDURE reg.usp_UpdateEstablecimiento
    @EstablecimientoId     INT,
    @NombreEstablecimiento NVARCHAR(200),
    @Ingresos              DECIMAL(14,2),
    @NumeroEmpleados       INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    UPDATE reg.Establecimiento
    SET NombreEstablecimiento = @NombreEstablecimiento,
        Ingresos              = @Ingresos,
        NumeroEmpleados       = @NumeroEmpleados
    WHERE EstablecimientoId = @EstablecimientoId;
    IF @@ROWCOUNT = 0 THROW 51020, 'Establecimiento no encontrado.', 1;
END
GO

/* ============================
   SP de catálogo de Municipios y Estados (para endpoints)
============================ */
CREATE PROCEDURE reg.usp_GetMunicipios
AS
BEGIN
    SET NOCOUNT ON;
    SELECT m.MunicipioId, m.Nombre
    FROM reg.Municipio m
    ORDER BY m.Nombre;
END
GO

CREATE PROCEDURE reg.usp_GetEstadosComerciante
AS
BEGIN
    SET NOCOUNT ON;
    SELECT e.EstadoId, e.Nombre
    FROM reg.EstadoComerciante e
    ORDER BY e.Nombre;
END
GO

/* ============================
   RETO 03: DATOS SEMILLA
   - 2 Usuarios (1 por rol)
   - 5 Comerciantes
   - 10 Establecimientos (distribución aleatoria)
============================ */
DELETE FROM reg.Usuario;
SET IDENTITY_INSERT reg.Usuario ON;
-- NOTA: PasswordHash de ejemplo (SHA-256 de "TempPassword123!")
INSERT INTO reg.Usuario (UsuarioId, Nombre, Correo, PasswordHash, Rol, Activo, CreadoUtc)
VALUES
(1, N'Admin General', N'admin@demo.com', 
   0x9204BC018668F60CBD4ABCFC88E2C387E1976354AD2B7BF158CCBACD4F20C709, 
   'Administrador', 1, SYSUTCDATETIME()),
(2, N'Auxiliar Uno',  N'aux1@demo.com',  
   0x9204BC018668F60CBD4ABCFC88E2C387E1976354AD2B7BF158CCBACD4F20C709, 
   'Auxiliar', 1, SYSUTCDATETIME());
SET IDENTITY_INSERT reg.Usuario OFF;
GO

-- Establecer contexto de usuario (simular que el Admin realiza el seed)
EXEC reg.usp_SetCurrentUserContext @UsuarioId = 1;
GO

-- Municipios semilla (catálogo)
DELETE FROM reg.Municipio;
INSERT INTO reg.Municipio (Nombre)
VALUES (N'Barranquilla'),(N'Bogotá'),(N'Bucaramanga'),(N'Cali'),(N'Medellín');
GO

-- Estados Comerciante semilla (catálogo)
DELETE FROM reg.EstadoComerciante;
SET IDENTITY_INSERT reg.EstadoComerciante ON;
INSERT INTO reg.EstadoComerciante (EstadoId, Nombre)
VALUES 
(1, N'Activo'),
(2, N'Inactivo');
SET IDENTITY_INSERT reg.EstadoComerciante OFF;
GO

-- Comerciantes semilla (5) con MunicipioId y EstadoId aleatorios
DELETE FROM reg.Comerciante;
DECLARE @c INT = 0;
WHILE @c < 5
BEGIN
    DECLARE @municipioId INT = (SELECT TOP 1 MunicipioId FROM reg.Municipio ORDER BY NEWID());
    DECLARE @estadoId INT = (SELECT TOP 1 EstadoId FROM reg.EstadoComerciante ORDER BY NEWID());

    INSERT INTO reg.Comerciante (NombreORazonSocial, MunicipioId, EstadoId, Telefono, Correo)
    VALUES (
        CONCAT(N'Comerciante ', @c + 1, N' ', SUBSTRING(CONVERT(NVARCHAR(36), NEWID()),1,4)),
        @municipioId,
        @estadoId,
        CASE WHEN ABS(CHECKSUM(NEWID()))%2 = 0 THEN NULL ELSE CONCAT(N'3', RIGHT(ABS(CHECKSUM(NEWID())),9)) END,
        CASE WHEN ABS(CHECKSUM(NEWID()))%2 = 0 THEN NULL ELSE CONCAT(N'comer', @c+1, N'_', RIGHT(CONVERT(NVARCHAR(36), NEWID()),4), N'@mail.com') END
    );
    SET @c += 1;
END
GO

-- Establecimientos semilla (10) con asignación aleatoria a comerciantes
DELETE FROM reg.Establecimiento;
DECLARE @total INT = 0;
WHILE @total < 10
BEGIN
    DECLARE @comId INT = (SELECT TOP 1 ComercianteId FROM reg.Comerciante ORDER BY NEWID());
    IF @comId IS NOT NULL
    BEGIN
        INSERT INTO reg.Establecimiento (ComercianteId, NombreEstablecimiento, Ingresos, NumeroEmpleados)
        VALUES (
            @comId,
            CONCAT(N'Establecimiento ', @total + 1, N' ', SUBSTRING(CONVERT(NVARCHAR(36), NEWID()),1,3)),
            CAST((ABS(CHECKSUM(NEWID())) % 9000000) / 100.0 + 1000.00 AS DECIMAL(14,2)),
            ABS(CHECKSUM(NEWID())) % 50
        );
    END
    ELSE BREAK;
    SET @total += 1;
END
GO

/* ============================
   RETO 04: CONSULTA DE COMERCIANTES ACTIVOS CON MÉTRICAS
============================ */
-- TVF auxiliar con métricas por comerciante (usa JOIN a Municipio y EstadoComerciante)
CREATE FUNCTION reg.ufn_ComercianteStats()
RETURNS TABLE
AS
RETURN
(
    SELECT 
        c.ComercianteId,
        c.NombreORazonSocial,
        m.Nombre AS Municipio,
        ec.Nombre AS Estado,
        c.Telefono,
        c.Correo,
        c.FechaRegistroUtc,
        COUNT(e.EstablecimientoId)                    AS CantidadEstablecimientos,
        CAST(SUM(ISNULL(e.Ingresos,0)) AS DECIMAL(14,2)) AS TotalIngresos,
        SUM(ISNULL(e.NumeroEmpleados,0))              AS CantidadEmpleados
    FROM reg.Comerciante c
    INNER JOIN reg.Municipio m ON m.MunicipioId = c.MunicipioId
    INNER JOIN reg.EstadoComerciante ec ON ec.EstadoId = c.EstadoId
    LEFT JOIN reg.Establecimiento e ON e.ComercianteId = c.ComercianteId
    GROUP BY c.ComercianteId, c.NombreORazonSocial, m.Nombre, ec.Nombre, c.Telefono, c.Correo, c.FechaRegistroUtc
);
GO

-- SP que retorna comerciantes ACTivos ordenados por # establecimientos desc
CREATE PROCEDURE reg.usp_GetComerciantesActivos
AS
BEGIN
    SET NOCOUNT ON;
    SELECT 
        s.NombreORazonSocial,
        s.Municipio,
        s.Telefono,
        s.Correo,
        s.FechaRegistroUtc,
        s.Estado,
        s.CantidadEstablecimientos,
        s.TotalIngresos,
        s.CantidadEmpleados
    FROM reg.ufn_ComercianteStats() s
    WHERE s.Estado = 'Activo'
    ORDER BY s.CantidadEstablecimientos DESC, s.NombreORazonSocial ASC;
END
GO

/* ============================
   PRUEBAS RÁPIDAS
============================ */
-- 1) Catálogos
EXEC reg.usp_GetMunicipios;
GO
EXEC reg.usp_GetEstadosComerciante;
GO
-- 2) Consultar comerciantes activos con métricas
EXEC reg.usp_GetComerciantesActivos;
GO
-- 3) Probar auditoría por trigger (cambiar algo en Establecimiento/Comerciante)
DECLARE @anyEst INT = (SELECT TOP 1 EstablecimientoId FROM reg.Establecimiento ORDER BY NEWID());
EXEC reg.usp_SetCurrentUserContext @UsuarioId = 2; -- simular auxiliar
UPDATE reg.Establecimiento SET Ingresos = Ingresos + 100.00 WHERE EstablecimientoId = @anyEst;
SELECT EstablecimientoId, FechaActualizacionUtc, UsuarioActualizacionId FROM reg.Establecimiento WHERE EstablecimientoId = @anyEst;
GO

/* ============================
   NOTAS
   - Los triggers dependen de SESSION_CONTEXT('UsuarioId'); si no se configura, mantendrán el valor actual (o 1 por DEFAULT).
   - Normalización completa: Comerciante referencia a Municipio y EstadoComerciante por FK.
   - Se eliminaron los campos VARCHAR/NVARCHAR directos y se reemplazaron por relaciones normalizadas.
   - Los seeds usan NEWID() + CHECKSUM para pseudo-aleatoriedad.
   - Nuevos endpoints de catálogo: usp_GetMunicipios y usp_GetEstadosComerciante.
============================ */
