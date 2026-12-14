import importlib
from pathlib import Path

import toga
from toga.style import Pack


class WoobTest(toga.App):
    def startup(self):
        self.result = toga.Label("Prêt à vérifier les composants embarqués.")
        button = toga.Button("Tester Woob et BoursoBank", on_press=self.check)
        content = toga.Box(
            children=[button, self.result],
            style=Pack(direction="column", margin=16),
        )
        self.main_window = toga.MainWindow(title=self.formal_name)
        self.main_window.content = content
        self.main_window.show()

    def check(self, widget):
        try:
            importlib.import_module("lxml.etree")
            importlib.import_module("PIL.Image")
            from woob.core.modules import ModulesLoader

            modules = Path(__file__).parent / "bank_modules"
            module = ModulesLoader(str(modules)).get_or_load_module("boursorama")
            for name in ("iter_accounts", "iter_history"):
                if not callable(getattr(module.klass, name, None)):
                    raise RuntimeError(f"Méthode indisponible : {name}")
        except Exception as error:
            self.result.text = f"Échec du chargement : {type(error).__name__} — {error}"
        else:
            self.result.text = "Connecteur chargé. Aucune connexion bancaire effectuée."


def main():
    return WoobTest()
