import asyncio

from app.errores import SistemaSaturado


class Mamparo:
    """Limita la concurrencia en escrituras usando un semaforo."""

    def __init__(self, maximo: int) -> None:
        self._sem = asyncio.Semaphore(maximo)

    async def __aenter__(self) -> "Mamparo":
        try:
            await asyncio.wait_for(self._sem.acquire(), timeout=0.05)
        except TimeoutError as exc:
            raise SistemaSaturado(reintentar_en=1) from exc
        return self

    async def __aexit__(self, *_exc) -> None:
        self._sem.release()