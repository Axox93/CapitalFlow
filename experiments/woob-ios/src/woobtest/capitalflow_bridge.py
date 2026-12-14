import json
import traceback
from itertools import islice
from pathlib import Path

from woob.capabilities.base import empty
from woob.browser.pages import FormNotFound
from woob.core.woob import WoobBase
from woob.exceptions import AppValidation, BrowserIncorrectPassword, SentOTPQuestion

backend = None
accounts = []
pending = None


def value(item):
    return None if empty(item) else str(item)


def read(operation, index):
    global accounts
    if operation == "accounts":
        accounts = list(backend.iter_accounts())
        return {"accounts": [
            {"index": i, "label": value(a.label) or "Compte BoursoBank",
             "balance": value(a.balance), "currency": value(a.currency)}
            for i, a in enumerate(accounts)
        ]}
    account = accounts[index]
    return {"transactions": [
        {"date": value(row.date), "label": value(row.label), "amount": value(row.amount)}
        for row in islice(backend.iter_history(account), 100)
    ]}


def dispatch(request):
    global backend, accounts, pending
    action = request["action"]
    try:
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
                "boursorama", params={"login": request["login"], "password": request["password"],
                                     "request_information": True}
            )
            operation, index = "accounts", None
        elif action == "history":
            operation, index = "history", request["index"]
        elif action == "resume" and pending is not None:
            operation, index, field = pending
            backend.config[field].set(True if field == "resume" else request["code"])
        else:
            return {"error": "Connectez-vous de nouveau à BoursoBank."}
        pending = None
        return read(operation, index)
    except AppValidation:
        pending = operation, index, "resume"
        return {"challenge": "app"}
    except SentOTPQuestion as error:
        field = error.fields[0].id
        if field in ("code", "email_code"):
            pending = operation, index, field
            return {"challenge": "code"}
        return {"error": "Ouvrez BoursoBank pour traiter cette demande de sécurité."}
    except BrowserIncorrectPassword:
        return {"error": "Connexion refusée. Vérifiez vos identifiants dans BoursoBank."}
    except FormNotFound as error:
        frames = traceback.extract_tb(error.__traceback__)
        location = next(
            (f"{Path(frame.filename).name}:{frame.lineno}"
             for frame in reversed(frames) if Path(frame.filename).parent.name == "boursorama"),
            "formulaire bancaire",
        )
        return {"error": (
            "Woob ne retrouve pas le formulaire attendu. Vérifiez dans l’app BoursoBank si une "
            f"action est demandée. Si cela persiste, communiquez ce repère : {location}."
        )}
    except Exception as error:
        return {"error": f"Lecture BoursoBank interrompue ({type(error).__name__})."}


def execute(payload):
    return json.dumps(dispatch(json.loads(payload)), ensure_ascii=True)
