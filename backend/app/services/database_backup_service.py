from __future__ import annotations

import hashlib
import json
import os
import sqlite3
import tempfile
from contextlib import closing
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable

from app.database.athena_database import AthenaDatabase


@dataclass(frozen=True)
class DatabaseBackupMetadata:
    format_version: int
    created_at_utc: str
    schema_version: int
    sha256: str
    size_bytes: int

    def to_dict(self) -> dict[str, Any]:
        return {
            "format_version": self.format_version,
            "created_at_utc": self.created_at_utc,
            "schema_version": self.schema_version,
            "sha256": self.sha256,
            "size_bytes": self.size_bytes,
        }


@dataclass(frozen=True)
class DatabaseBackupRetentionResult:
    kept: tuple[str, ...]
    deleted: tuple[str, ...]

    def to_dict(self) -> dict[str, Any]:
        return {
            "kept": list(self.kept),
            "deleted": list(self.deleted),
        }


@dataclass(frozen=True)
class DatabaseRestoreDrillResult:
    backup: str
    schema_version: int
    verified_at_utc: str

    def to_dict(self) -> dict[str, Any]:
        return {
            "backup": self.backup,
            "schema_version": self.schema_version,
            "verified_at_utc": self.verified_at_utc,
        }


class DatabaseBackupService:
    FORMAT_VERSION = 1
    MANIFEST_SUFFIX = ".manifest.json"

    def __init__(
        self,
        database: AthenaDatabase,
    ) -> None:
        self._database = database

    def create_backup(
        self,
        backup_path: str | Path,
    ) -> DatabaseBackupMetadata:
        source_path = self._database.database_path
        destination = Path(backup_path)

        if not source_path.exists():
            raise FileNotFoundError(
                "La base de datos de ATHENA no existe."
            )

        if self._same_path(
            source_path,
            destination,
        ):
            raise ValueError(
                "El backup no puede sobrescribir la base de datos activa."
            )

        manifest_path = self.manifest_path_for(
            destination
        )

        if destination.exists() or manifest_path.exists():
            raise FileExistsError(
                "El destino de backup ya existe; ATHENA no lo sobrescribe."
            )

        destination.parent.mkdir(
            parents=True,
            exist_ok=True,
        )


        # Each invocation gets its own staging directory on the destination
        # filesystem. A deterministic .tmp path could be clobbered by another
        # backup process, and os.replace could overwrite a concurrent backup.
        with tempfile.TemporaryDirectory(
            prefix=f".{destination.name}.staging-",
            dir=destination.parent,
        ) as staging:
            temporary_backup = Path(staging) / destination.name
            temporary_manifest = Path(staging) / manifest_path.name

            # A backup must never invoke AthenaDatabase.connect(), which
            # configures WAL on the live source and requires write authority.
            # SQLite's read-only online backup still includes committed WAL.
            with closing(sqlite3.connect(
                source_path.resolve().as_uri() + "?mode=ro", uri=True,
            )) as source:
                with closing(sqlite3.connect(temporary_backup)) as target:
                    source.backup(target)
                    target.commit()

            schema_version = self._validate_database_file(temporary_backup)
            metadata = DatabaseBackupMetadata(
                format_version=self.FORMAT_VERSION,
                created_at_utc=datetime.now(timezone.utc).isoformat(),
                schema_version=schema_version,
                sha256=self._sha256(temporary_backup),
                size_bytes=temporary_backup.stat().st_size,
            )
            temporary_manifest.write_text(
                json.dumps(metadata.to_dict(), indent=2, sort_keys=True) + "\n",
                encoding="utf-8",
            )

            # Verify-and-retain is not crash-safe unless the new pair has
            # reached stable storage before older recovery points are pruned.
            # Windows _commit (os.fsync) requires a writable descriptor.
            # Only our own staging pair is opened for update; the live source
            # and any existing published backup remain read-only/unmodified.
            for staged_path in (temporary_backup, temporary_manifest):
                # A permissive process umask must not make account recovery data
                # readable by other local users after the private staging is gone.
                if os.name == "posix":
                    staged_path.chmod(0o600)
                with staged_path.open("r+b") as staged_file:
                    os.fsync(staged_file.fileno())

            # Hard-link publication never overwrites concurrent evidence.
            os.link(temporary_backup, destination)
            try:
                os.link(temporary_manifest, manifest_path)
                self._fsync_directory(destination.parent)
            except Exception:
                # On failure remove only inodes published by this invocation.
                for staged_path, published_path in (
                    (temporary_manifest, manifest_path),
                    (temporary_backup, destination),
                ):
                    if published_path.exists() and os.path.samefile(
                        staged_path, published_path
                    ):
                        published_path.unlink()
                raise
            return metadata

    def verify_backup(
        self,
        backup_path: str | Path,
    ) -> DatabaseBackupMetadata:
        source = Path(backup_path)
        manifest_path = self.manifest_path_for(
            source
        )

        if not source.is_file():
            raise FileNotFoundError(
                "No existe el fichero de backup."
            )

        if not manifest_path.is_file():
            raise FileNotFoundError(
                "El backup no tiene manifiesto de integridad."
            )

        metadata = self._read_manifest(
            manifest_path
        )
        self._validate_manifest_metadata(
            metadata
        )

        if metadata.format_version != self.FORMAT_VERSION:
            raise RuntimeError(
                "El formato del backup no es compatible con esta versión de ATHENA."
            )

        actual_size = source.stat().st_size
        if actual_size != metadata.size_bytes:
            raise RuntimeError(
                "El tamaño del backup no coincide con su manifiesto."
            )

        actual_digest = self._sha256(
            source
        )
        if actual_digest != metadata.sha256:
            raise RuntimeError(
                "El checksum SHA-256 del backup no coincide."
            )

        schema_version = self._validate_database_file(
            source
        )
        if schema_version != metadata.schema_version:
            raise RuntimeError(
                "La versión de esquema del backup no coincide con su manifiesto."
            )

        return metadata

    def restore_backup(
        self,
        backup_path: str | Path,
        destination_path: str | Path,
    ) -> DatabaseBackupMetadata:
        source = Path(backup_path)
        destination = Path(destination_path)

        metadata = self.verify_backup(
            source
        )

        if self._same_path(
            source,
            destination,
        ):
            raise ValueError(
                "El destino restaurado debe ser distinto del backup."
            )

        if self._same_path(
            self._database.database_path,
            destination,
        ):
            raise ValueError(
                "La restauración en caliente sobre la base activa está bloqueada."
            )

        if destination.exists():
            raise FileExistsError(
                "El destino de restauración ya existe; ATHENA no lo sobrescribe."
            )

        destination.parent.mkdir(
            parents=True,
            exist_ok=True,
        )


        # Use unique same-filesystem staging and exclusive publication. An
        # existing destination created after the preflight must never be lost.
        with tempfile.TemporaryDirectory(
            prefix=f".{destination.name}.restore-",
            dir=destination.parent,
        ) as staging:
            temporary_destination = Path(staging) / destination.name
            source_connection = sqlite3.connect(
                source.resolve().as_uri() + "?mode=ro&immutable=1",
                uri=True,
            )
            target_connection = sqlite3.connect(temporary_destination)
            try:
                source_connection.backup(target_connection)
                target_connection.commit()
            finally:
                target_connection.close()
                source_connection.close()

            restored_schema = self._validate_database_file(temporary_destination)
            if restored_schema != metadata.schema_version:
                raise RuntimeError(
                    "La restauración no conserva la versión de esquema esperada."
                )

            # Flush our fully verified staging file before publishing its name.
            # r+b is required by Windows _commit; never reopen the source for write.
            if os.name == "posix":
                temporary_destination.chmod(0o600)
            with temporary_destination.open("r+b") as restored_file:
                os.fsync(restored_file.fileno())
            os.link(temporary_destination, destination)
            try:
                self._fsync_directory(destination.parent)
            except Exception:
                # A concurrent replacement belongs to its writer, not this restore.
                if destination.exists() and os.path.samefile(temporary_destination, destination):
                    destination.unlink()
                raise
            return metadata

    def run_restore_drill(
        self,
        backup_path: str | Path,
        *,
        working_directory: str | Path | None = None,
    ) -> DatabaseRestoreDrillResult:
        source = Path(backup_path)
        metadata = self.verify_backup(
            source
        )

        drill_parent: Path | None = None
        if working_directory is not None:
            drill_parent = Path(working_directory)
            drill_parent.mkdir(
                parents=True,
                exist_ok=True,
            )
            if self._same_path(
                self._database.database_path.parent,
                drill_parent,
            ):
                raise ValueError(
                    "El restore drill no puede usar el directorio de la base activa."
                )

        with tempfile.TemporaryDirectory(
            prefix="athena-restore-drill-",
            dir=drill_parent,
        ) as temporary_directory:
            restored_path = Path(temporary_directory) / "athena-restored.db"
            restored_metadata = self.restore_backup(
                source,
                restored_path,
            )
            restored_schema = self._validate_database_file(
                restored_path
            )

            if restored_metadata != metadata:
                raise RuntimeError(
                    "El restore drill no conserva los metadatos esperados del backup."
                )
            if restored_schema != metadata.schema_version:
                raise RuntimeError(
                    "El restore drill no conserva la versión de esquema esperada."
                )

        return DatabaseRestoreDrillResult(
            backup=str(source),
            schema_version=metadata.schema_version,
            verified_at_utc=datetime.now(
                timezone.utc
            ).isoformat(),
        )

    def apply_retention(
        self,
        backup_directory: str | Path,
        *,
        keep_last: int,
        filename_prefix: str = "athena-",
        guard: Callable[[], None] | None = None,
    ) -> DatabaseBackupRetentionResult:
        if keep_last < 1:
            raise ValueError(
                "La retención debe conservar al menos un backup."
            )
        self.validate_filename_prefix(filename_prefix)

        directory = Path(backup_directory)
        if not directory.is_dir():
            raise FileNotFoundError(
                "El directorio de backups no existe."
            )

        # An interrupted publication can leave an orphaned database. Never
        # delete older verified recovery points while such a gap exists.
        for backup_path in directory.glob(f"{filename_prefix}*.db"):
            if not self.manifest_path_for(backup_path).is_file():
                raise RuntimeError(
                    "Existe un backup administrado sin manifiesto; retención bloqueada."
                )

        manifests = sorted(
            directory.glob(
                f"{filename_prefix}*.db{self.MANIFEST_SUFFIX}"
            )
        )
        verified: list[tuple[datetime, Path]] = []

        # Fail closed: verify every managed pair before deleting anything.
        for manifest_path in manifests:
            backup_name = manifest_path.name[: -len(self.MANIFEST_SUFFIX)]
            backup_path = manifest_path.with_name(
                backup_name
            )
            metadata = self.verify_backup(
                backup_path
            )
            created_at = self._parse_created_at_utc(
                metadata.created_at_utc
            )
            verified.append(
                (created_at, backup_path)
            )

        verified.sort(
            key=lambda item: (
                item[0],
                item[1].name,
            ),
            reverse=True,
        )
        kept_paths = [
            path
            for _, path in verified[:keep_last]
        ]
        deleted_paths = [
            path
            for _, path in verified[keep_last:]
        ]

        for backup_path in deleted_paths:
            manifest_path = self.manifest_path_for(
                backup_path
            )
            # A mount can disappear while the full retention inventory is
            # being verified. Recheck the recovery boundary at each unlink,
            # not only before entering this destructive operation.
            if guard is not None:
                guard()
            backup_path.unlink()
            if guard is not None:
                guard()
            manifest_path.unlink()

        return DatabaseBackupRetentionResult(
            kept=tuple(
                str(path)
                for path in kept_paths
            ),
            deleted=tuple(
                str(path)
                for path in deleted_paths
            ),
        )

    @staticmethod
    def _fsync_directory(directory: Path) -> None:
        """Durably publish directory entries on POSIX, without off-site claims."""
        if os.name != "posix":
            # Windows has no portable directory fsync API in this service.
            return
        descriptor = os.open(directory, os.O_RDONLY | getattr(os, "O_DIRECTORY", 0))
        try:
            os.fsync(descriptor)
        finally:
            os.close(descriptor)

    @staticmethod
    def validate_filename_prefix(prefix: str) -> None:
        # The prefix is interpolated into glob patterns during retention.
        # Wildcards could select and delete backups outside the intended family.
        if (
            not prefix
            or Path(prefix).name != prefix
            or any(character in prefix for character in ("*", "?", "[", "]", "/", "\\", "\x00"))
        ):
            raise ValueError("El prefijo de backup no es válido.")

    @staticmethod
    def manifest_path_for(
        backup_path: str | Path,
    ) -> Path:
        path = Path(backup_path)
        return path.with_name(
            f"{path.name}{DatabaseBackupService.MANIFEST_SUFFIX}"
        )

    def _validate_database_file(
        self,
        database_path: Path,
    ) -> int:
        connection = sqlite3.connect(
            database_path.resolve().as_uri() + "?mode=ro&immutable=1",
            uri=True,
        )
        connection.row_factory = sqlite3.Row
        try:
            integrity_rows = connection.execute(
                "PRAGMA integrity_check"
            ).fetchall()
            integrity_messages = [
                str(row[0])
                for row in integrity_rows
            ]
            if integrity_messages != ["ok"]:
                raise RuntimeError(
                    "El backup no supera PRAGMA integrity_check."
                )

            row = connection.execute(
                """
                SELECT value
                FROM schema_metadata
                WHERE key = 'schema_version'
                """
            ).fetchone()
            if row is None:
                raise RuntimeError(
                    "El backup no contiene versión de esquema ATHENA."
                )

            try:
                schema_version = int(
                    row["value"]
                )
            except (TypeError, ValueError) as exc:
                raise RuntimeError(
                    "La versión de esquema del backup no es válida."
                ) from exc

            if schema_version > AthenaDatabase.SCHEMA_VERSION:
                raise RuntimeError(
                    "El backup usa un esquema más reciente que esta versión de ATHENA."
                )

            return schema_version
        except sqlite3.DatabaseError as exc:
            raise RuntimeError(
                "El fichero no es una base SQLite ATHENA válida."
            ) from exc
        finally:
            connection.close()

    def _read_manifest(
        self,
        manifest_path: Path,
    ) -> DatabaseBackupMetadata:
        try:
            raw = json.loads(
                manifest_path.read_text(
                    encoding="utf-8"
                )
            )
            if not isinstance(raw, dict):
                raise TypeError

            return DatabaseBackupMetadata(
                format_version=int(
                    raw["format_version"]
                ),
                created_at_utc=str(
                    raw["created_at_utc"]
                ),
                schema_version=int(
                    raw["schema_version"]
                ),
                sha256=str(
                    raw["sha256"]
                ),
                size_bytes=int(
                    raw["size_bytes"]
                ),
            )
        except (
            KeyError,
            TypeError,
            ValueError,
            json.JSONDecodeError,
        ) as exc:
            raise RuntimeError(
                "El manifiesto del backup no es válido."
            ) from exc

    @classmethod
    def _validate_manifest_metadata(
        cls,
        metadata: DatabaseBackupMetadata,
    ) -> None:
        cls._parse_created_at_utc(metadata.created_at_utc)
        if metadata.format_version <= 0:
            raise RuntimeError(
                "La versión de formato del manifiesto debe ser positiva."
            )
        if metadata.schema_version <= 0:
            raise RuntimeError(
                "La versión de esquema del manifiesto debe ser positiva."
            )
        if metadata.size_bytes <= 0:
            raise RuntimeError(
                "El tamaño declarado del backup debe ser positivo."
            )
        digest = metadata.sha256.strip().lower()
        if len(digest) != 64 or any(
            character not in "0123456789abcdef"
            for character in digest
        ):
            raise RuntimeError(
                "El checksum SHA-256 del manifiesto no es válido."
            )

    @staticmethod
    def _parse_created_at_utc(
        raw: str,
    ) -> datetime:
        try:
            value = datetime.fromisoformat(
                raw
            )
        except ValueError as exc:
            raise RuntimeError(
                "La fecha del manifiesto de backup no es válida."
            ) from exc
        if value.tzinfo is None or value.utcoffset() is None:
            raise RuntimeError(
                "La fecha del manifiesto de backup debe incluir zona horaria."
            )
        return value.astimezone(
            timezone.utc
        )

    @staticmethod
    def _sha256(
        path: Path,
    ) -> str:
        digest = hashlib.sha256()
        with path.open("rb") as handle:
            for chunk in iter(
                lambda: handle.read(1024 * 1024),
                b"",
            ):
                digest.update(
                    chunk
                )
        return digest.hexdigest()

    @staticmethod
    def _same_path(
        left: Path,
        right: Path,
    ) -> bool:
        return left.expanduser().resolve() == right.expanduser().resolve()

    @staticmethod
    def _remove_if_exists(
        path: Path,
    ) -> None:
        try:
            path.unlink()
        except FileNotFoundError:
            pass