import json
import traceback
from itertools import islice
from pathlib import Path

from woob.capabilities.base import empty
from woob.browser.pages import FormNotFound
from woob.core.woob import WoobBase
from woob.exceptions import AppValidation, BrowserIncorrectPassword, BrowserQuestion

backend = None
accounts = []
pending = None
sessions = {}
BANKS = {"boursorama": "BoursoBank", "fortuneo": "Fortuneo", "hellobank": "Hello bank!"}


def value(item):
    return None if empty(item) else str(item)


def account_reply():
    return {"accounts": [
        {"index": i, "label": value(a.label) or "Compte bancaire",
         "balance": value(a.balance), "currency": value(a.currency)}
        for i, a in enumerate(accounts)
    ]}


def read(operation, index, month):
    global accounts
    if operation == "accounts":
        accounts = list(backend.iter_accounts())
        return account_reply()
    account = accounts[index]
    transactions = []
    for offset, row in enumerate(islice(backend.iter_history(account), 5001)):
        if offset == 5000:
            return {"transactions": transactions, "historyLimited": True}
        date = value(row.date)
        if date and date[:7] == month:
            transactions.append({"date": date, "label": value(row.label), "amount": value(row.amount)})
    return {"transactions": transactions, "historyLimited": False}


def dispatch(request):
    global backend, accounts, pending
    bank = request.get("bank", "boursorama")
    if bank not in BANKS:
        return {"error": "Banque indisponible."}
    backend, accounts, pending = sessions.get(bank, (None, [], None))
    try:
        return dispatch_bank(request, bank)
    finally:
        sessions[bank] = (backend, accounts, pending)
        backend, accounts, pending = None, [], None


def dispatch_bank(request, bank):
    global backend, accounts, pending
    action = request["action"]
    operation, index, month = "accounts", None, None
    try:
        if action == "session":
            if pending is not None:
                # Restart a pending history read from its original preview screen
                # so the app can obtain a fresh destination selection.
                operation, _, _, field = pending
                if operation == "accounts":
                    return {"challenge": "app" if field == "resume" else "code"}
                return {"error": "Une confirmation bancaire est en attente. Reconnectez-vous pour reprendre."}
            return account_reply()
        if action == "reset":
            if backend is not None:
                backend.deinit()
            backend, accounts, pending = None, [], None
            return {}
        if action == "login":
            if backend is not None:
                backend.deinit()
            backend, accounts, pending = None, [], None
            root = Path(__file__).parent / "bank_modules"
            backend = WoobBase(modules_path=str(root)).build_backend(
                bank, params={"login": request["login"], "password": request["password"],
                                     "request_information": True}
            )
            operation, index = "accounts", None
        elif action == "history":
            operation, index = "history", request["index"]
            month = request["month"]
        elif action == "resume" and pending is not None:
            operation, index, month, field = pending
            backend.config[field].set(True if field == "resume" else request["code"])
        else:
            return {"error": "Connectez-vous de nouveau à votre banque."}
        pending = None
        return read(operation, index, month)
    except AppValidation:
        pending = operation, index, month, "resume"
        return {"challenge": "app"}
    except BrowserQuestion as error:
        field = error.fields[0].id if error.fields else None
        if field in ("code", "email_code", "otp", "otp_sms", "otp_email", "pin_code") and field in backend.config:
            pending = operation, index, month, field
            return {"challenge": "code"}
        return {"error": "Ouvrez votre application bancaire pour traiter cette demande de sécurité."}
    except BrowserIncorrectPassword:
        return {"error": "Connexion refusée. Vérifiez vos identifiants dans votre application bancaire."}
    except FormNotFound as error:
        frames = traceback.extract_tb(error.__traceback__)
        location = next(
            (f"{Path(frame.filename).name}:{frame.lineno}"
             for frame in reversed(frames) if Path(frame.filename).parent.name in (bank, "bnp", "bnporc")),
            "formulaire bancaire",
        )
        return {"error": (
            "Woob ne retrouve pas le formulaire attendu. Vérifiez dans votre app bancaire si une "
            f"action est demandée. Si cela persiste, communiquez ce repère : {location}."
        )}
    except Exception as error:
        return {"error": f"Lecture {BANKS[bank]} interrompue ({type(error).__name__})."}


def execute(payload):
    return json.dumps(dispatch(json.loads(payload)), ensure_ascii=True)
