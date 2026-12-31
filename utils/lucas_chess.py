"""lucas_chess.py

Read and update the external engine list for the Windows and Linux installers.
Lucas Chess saves paths relative to its bin folder or as absolute paths.
"""

# cspell:ignore autor

import io
import os
import pickle
import shutil
import sys
import types
from pathlib import Path

# Paths are relative to the workspace root, beside the day folders
LAUNCHER = "bat" if os.name == "nt" else "sh"
RUST_FOLDER = "rust_engines" if os.name == "nt" else "rust_engines/linux"
EXECUTABLE = ".exe" if os.name == "nt" else ""
ENGINE_FILES = {
    "Remus1": f"Day 1 - Remus1 plays legal chess/Remus1/remus1.{LAUNCHER}",
    "Remus2": f"Day 2 - Remus2 searches ahead/Remus2/remus2.{LAUNCHER}",
    "Remus3": f"Day 3 - Remus3 adds the biggest gains/Remus3/remus3.{LAUNCHER}",
    "Remus4": f"Day 4 - Remus4 adds everything else/Remus4/remus4.{LAUNCHER}",
    "Remus5": f"{RUST_FOLDER}/Remus5/remus5{EXECUTABLE}",
    "Remus6": f"{RUST_FOLDER}/Remus6/remus6{EXECUTABLE}",
    "Remus7": f"{RUST_FOLDER}/Remus7/remus7{EXECUTABLE}",
    "Remus8": f"{RUST_FOLDER}/Remus8/remus8{EXECUTABLE}",
}

# Explicit selections keep student laptops within the workshop resource settings
WORKSHOP_OPTIONS = {"Hash": "512", "Threads": 4}


for module_name in ("Code", "Code.Engines", "Code.Engines.Engines"):
    if module_name not in sys.modules:
        sys.modules[module_name] = types.ModuleType(module_name)
OPTION = type("OpcionUCI", (), {"__module__": "Code.Engines.Engines"})
setattr(sys.modules[OPTION.__module__], OPTION.__name__, OPTION)


class SettingsReader(pickle.Unpickler):
    """Read saved option containers without importing the Lucas Chess application."""

    def find_class(self, module: str, name: str) -> type:
        if (module, name) == (OPTION.__module__, OPTION.__name__):
            return OPTION
        raise ValueError(f"Unsupported saved option class: {module}.{name}")


def read_engines(file_path: Path) -> list[dict | bytes]:
    """Return the engines in ExtEngines.pk, or an empty list if it does not exist."""
    engines = []
    if not file_path.is_file():
        return engines
    # The file holds a list of byte strings, and each one holds one engine's settings
    for engine_bytes in SettingsReader(io.BytesIO(file_path.read_bytes())).load():
        try:
            engines.append(SettingsReader(io.BytesIO(engine_bytes)).load())
        except ValueError:
            # Some entries contain Lucas-specific option objects; preserve their bytes
            engines.append(engine_bytes)
    return engines


def write_engines(engines: list[dict | bytes], file_path: Path) -> None:
    """Save a list of engines in the format of ExtEngines.pk."""
    engine_list = []
    for engine in engines:
        if isinstance(engine, bytes):
            engine_list.append(engine)
        else:
            engine_list.append(pickle.dumps(engine, protocol=4))
    file_path.write_bytes(pickle.dumps(engine_list, protocol=4))


def set_workshop_options(engine: dict, name: str) -> bool:
    """Set Remus7/8 resource options in both the GUI cache and launch overrides.

    Return True when settings change. Other options, including pondering and
    diagnostics, retain their saved values. Hash is a combo string; Threads is
    a spin integer in the Lucas Chess option format.
    """
    if name not in ("Remus7", "Remus8"):
        return False
    changed = False
    selected = []
    for option_name, value in engine.get("_li_changed_options", []) or []:
        if option_name.casefold() not in ("hash", "threads"):
            selected.append((option_name, value))
    for option_name, value in WORKSHOP_OPTIONS.items():
        selected.append((option_name, value))
        for option in engine.get("_li_uci_options", []) or []:
            if (
                option.name.casefold() == option_name.casefold()
                and option.valor != value
            ):
                option.valor = value
                changed = True
    if selected != engine.get("_li_changed_options"):
        engine["_li_changed_options"] = selected
        changed = True
    if changed:
        print(f"{name}: Hash = 512 MiB, Threads = 4")
    return changed


def new_engine(name: str, engine_path: Path) -> dict:
    """Return the settings Lucas Chess saves when a person adds this engine by hand."""
    return {
        "_li_changed_options": [],
        "_li_uci_options": [],
        "_name": name,
        "args": [],
        "autor": "-",
        "book": "-",  # Explicitly use the engine's own book, not a GUI book
        "book_max_plies": 0,
        "book_rr": "mp",
        "elo": 0,
        "emulate_movetime": False,
        "id_author": "-",
        "id_info": "",
        "id_name": name,
        "key": name,
        "maxMultiPV": 0,
        "max_depth": 0,
        "max_time": 0.0,
        "menu": name,
        "min_fixed_depth": 0,
        "multiPV": 0,
        "nodes": 0,
        "nodes_compatible": None,
        "nomDebug": None,
        "parent_external": None,
        "path_exe": str(engine_path),
        "siDebug": False,
        "type": 1,
        "url": "",
        "version": "",
    }


def register_engine(
    engines: list[dict | bytes], name: str, engine_path: Path, bin_folder: Path
) -> bool:
    """
    Make sure one engine is in the list, and report whether the list changed.

    Parameters
    ----------
    engines : list[dict | bytes]
        The engines from ExtEngines.pk, changed in place.
    name : str
        The name of the engine, such as "Remus1".
    engine_path : Path
        The full path of the file this engine must run.
    bin_folder : Path
        The folder of LucasR. Lucas Chess saves many paths relative to it.

    Returns
    -------
    bool
        True if the list changed.
    """
    # The same file under any name counts as registered
    for engine in engines:
        if isinstance(engine, bytes):
            continue
        if (bin_folder / engine["path_exe"]).resolve() == engine_path:
            changed = set_workshop_options(engine, name)
            if engine.get("book") != "-":
                engine["book"] = "-"
                print(f"{name} uses only its own opening book")
                return True
            print(f"{name} is already registered as {engine['key']}")
            return changed

    for engine in engines:
        if isinstance(engine, bytes):
            continue
        if engine["key"] == name:
            print(f"{name} moved from {engine['path_exe']} to {engine_path}")
            engine["path_exe"] = str(engine_path)
            engine["book"] = "-"
            set_workshop_options(engine, name)
            return True

    print(f"{name} added, and it runs {engine_path}")
    engine = new_engine(name, engine_path)
    set_workshop_options(engine, name)
    engines.append(engine)
    return True


def register_engines(lucas_folder: Path, config_folder: Path) -> None:
    """
    Check all eight launch paths before saving any Lucas Chess settings.

    Parameters
    ----------
    lucas_folder : Path
        Lucas Chess installation folder.
    config_folder : Path
        Initialized user configuration folder.
    """
    remus_folder = Path(__file__).resolve().parents[1]
    if not config_folder.is_dir():
        print(
            f"Lucas Chess is not installed or initialized: {config_folder} does not exist"
        )
        sys.exit(1)

    engine_paths = {}
    for name, file_name in ENGINE_FILES.items():
        engine_paths[name] = remus_folder / file_name
        if not engine_paths[name].is_file():
            print(f"Nothing changed: {engine_paths[name]} does not exist")
            sys.exit(1)

        if os.name != "nt":
            if not os.access(engine_paths[name], os.X_OK):
                sys.exit(f"Nothing changed: {engine_paths[name]} is not executable")
            if engine_paths[name].suffix != ".sh":
                with engine_paths[name].open("rb") as engine_file:
                    if engine_file.read(4) != b"\x7fELF":
                        sys.exit(f"Nothing changed: {engine_paths[name]} is not ELF")

    file_path = config_folder / "ExtEngines.pk"
    engines = read_engines(file_path)
    print(f"Read {len(engines)} engines from {file_path}")

    list_changed = False
    for name, engine_path in engine_paths.items():
        if register_engine(engines, name, engine_path, lucas_folder / "bin"):
            list_changed = True

    if not list_changed:
        print("Nothing changed: every engine is already registered")
        return

    # Keep the first list found on this laptop, so it can be put back
    backup_path = config_folder / "ExtEngines_before_remus.pk"
    if file_path.is_file() and not backup_path.is_file():
        shutil.copy2(file_path, backup_path)
        print(f"Saved the old list as {backup_path}")

    write_engines(engines, file_path)
    print(f"Saved {len(engines)} engines in {file_path}")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(
            "Use install.ps1 -Repair or bash install.sh --repair from the Remus folder."
        )
    register_engines(Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve())
