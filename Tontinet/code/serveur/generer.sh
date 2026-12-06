#!/bin/sh
# Génère les souches gRPC Python à partir du contrat proto/tontinet.proto.
set -e
cd "$(dirname "$0")"
python -m grpc_tools.protoc -I proto --python_out=tontinet/pb --grpc_python_out=tontinet/pb proto/tontinet.proto
# Import relatif dans le code généré (sinon « import tontinet_pb2 » échoue dans le paquet)
sed -i 's/^import tontinet_pb2 as/from . import tontinet_pb2 as/' tontinet/pb/tontinet_pb2_grpc.py
touch tontinet/pb/__init__.py
