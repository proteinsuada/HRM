from alembic import context
from sqlalchemy import create_engine
from sqlalchemy.pool import NullPool

from app.database import database_url, schema_name

url = database_url().replace('postgresql://', 'postgresql+psycopg://', 1).replace('postgres://', 'postgresql+psycopg://', 1)
if context.is_offline_mode():
    context.configure(url=url, literal_binds=True, dialect_opts={'paramstyle': 'named'})
    with context.begin_transaction():
        context.run_migrations()
else:
    engine = create_engine(url, poolclass=NullPool,
                           connect_args={'options': f'-c search_path={schema_name()} -c timezone=UTC'})
    with engine.connect() as connection:
        context.configure(connection=connection)
        with context.begin_transaction():
            context.run_migrations()
    engine.dispose()
