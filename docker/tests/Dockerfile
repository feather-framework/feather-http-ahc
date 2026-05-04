FROM swift:6.1

WORKDIR /app

COPY Package.swift Package.resolved ./
RUN swift package resolve

COPY Sources ./Sources
COPY Tests ./Tests
COPY .swift-format ./
COPY .swiftformatignore ./
COPY LICENSE ./
COPY README.md ./

CMD ["swift", "test", "--parallel", "--enable-code-coverage"]
