import asyncio
from itertools import islice
from pathlib import Path

import toga
from toga.style import Pack
from woob.capabilities.base import empty
from woob.core.woob import WoobBase
from woob.exceptions import AppValidation, BrowserIncorrectPassword, SentOTPQuestion


def display(value):
    return "indisponible" if empty(value) else str(value)


class WoobTest(toga.App):
    def startup(self):
        self.backend = None
        self.accounts = []
        self.challenge = None
        self.selection = None
        self.history_button = None
        self.login = toga.TextInput(placeholder="Identifiant BoursoBank")
        self.password = toga.PasswordInput(placeholder="Mot de passe")
        self.code = toga.PasswordInput(placeholder="Code reçu par SMS ou e-mail")
        self.connect = toga.Button("Voir mes comptes", on_press=self.login_to_bank)
        self.confirm = toga.Button("Continuer l’authentification", on_press=self.resume, enabled=False)
        self.result = toga.MultilineTextInput(readonly=True, style=Pack(flex=1))
        self.result.value = "Connexion directe à BoursoBank. Identifiants et résultats gardés en mémoire pendant la session."
        self.account_controls = toga.Box(style=Pack(direction="column", gap=8))
        content = toga.Box(
            children=[self.login, self.password, self.connect, self.code, self.confirm,
                      self.account_controls, self.result],
            style=Pack(direction="column", margin=16, gap=8),
        )
        self.main_window = toga.MainWindow(title=self.formal_name)
        self.main_window.content = content
        self.main_window.show()

    def create_backend(self, login, password):
        modules = Path(__file__).parent / "bank_modules"
        woob = WoobBase(modules_path=str(modules))
        return woob.build_backend("boursorama", params={
            "login": login, "password": password, "request_information": True,
        })

    async def login_to_bank(self, widget):
        login, password = self.login.value.strip(), self.password.value
        if not login.isascii() or not login.isdigit() or not password:
            self.result.value = "Saisissez votre identifiant numérique et votre mot de passe."
            return
        self.password.value = ""
        self.code.value = ""
        self.backend = None
        self.accounts = []
        self.account_controls.clear()
        self.history_button = None
        await self.run_bank_request(lambda: self.load_accounts(login, password))

    async def load_accounts(self, login=None, password=None):
        if login is not None:
            self.backend = await asyncio.to_thread(self.create_backend, login, password)
        self.accounts = await asyncio.to_thread(lambda: list(self.backend.iter_accounts()))
        self.account_controls.clear()
        if self.accounts:
            self.selection = toga.Selection(items=[
                f"{index + 1}. {display(account.label)}"
                for index, account in enumerate(self.accounts)
            ])
            self.account_controls.add(self.selection)
            self.history_button = toga.Button("Voir les opérations du compte", on_press=self.show_history)
            self.account_controls.add(self.history_button)
        self.result.value = "\n".join(
            f"{index + 1}. {display(account.label)} — {display(account.balance)} {display(account.currency)}"
            for index, account in enumerate(self.accounts)
        ) or "Aucun compte disponible."

    async def show_history(self, widget):
        if not self.selection or not self.selection.value:
            return
        index = int(self.selection.value.split(".", 1)[0]) - 1
        await self.run_bank_request(lambda: self.load_history(index))

    async def load_history(self, index):
        account = self.accounts[index]
        rows = await asyncio.to_thread(
            lambda: list(islice(self.backend.iter_history(account), 30))
        )
        title = f"{display(account.label)} — {display(account.balance)} {display(account.currency)}"
        lines = [
            f"{display(row.date)} · {display(row.label)} · {display(row.amount)} {display(account.currency)}"
            for row in rows
        ]
        self.result.value = title + "\n\n" + ("\n".join(lines) or "Aucune opération retournée.")

    async def resume(self, widget):
        field, operation = self.challenge
        value = True if field == "resume" else self.code.value.strip()
        if value is not True and (not value.isascii() or not value.isdigit()):
            self.result.value = "Saisissez le code numérique reçu de BoursoBank."
            return
        self.code.value = ""
        self.backend.config[field].set(value)
        await self.run_bank_request(operation)

    async def run_bank_request(self, operation):
        self.connect.enabled = False
        self.confirm.enabled = False
        if self.history_button:
            self.history_button.enabled = False
        self.challenge = None
        self.result.value = "Lecture en cours auprès de BoursoBank…"
        try:
            await operation()
        except AppValidation:
            self.challenge = ("resume", self.load_accounts if not self.accounts else operation)
            self.result.value = "Validez la demande de connexion dans l’app BoursoBank, puis revenez ici et appuyez sur Continuer."
        except SentOTPQuestion as error:
            field = error.fields[0].id
            if field in ("code", "email_code"):
                self.challenge = (field, self.load_accounts if not self.accounts else operation)
                self.result.value = "Saisissez le code reçu de BoursoBank, puis appuyez sur Continuer."
            else:
                self.result.value = "Cette méthode de confirmation doit être traitée dans l’espace BoursoBank."
        except BrowserIncorrectPassword:
            self.result.value = "BoursoBank a refusé la connexion. Vérifiez vos identifiants avant de réessayer."
        except Exception as error:
            self.result.value = f"Lecture interrompue ({type(error).__name__}). Consultez votre application BoursoBank avant de réessayer."
        finally:
            self.connect.enabled = True
            self.confirm.enabled = self.challenge is not None
            if self.history_button:
                self.history_button.enabled = self.challenge is None


def main():
    return WoobTest()
