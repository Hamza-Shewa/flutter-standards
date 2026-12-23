import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';

/// Whether [element] is, or inherits from, the class [name] of [package].
bool inheritsFrom(Element? element, String name, String package) =>
    element is InterfaceElement &&
    (_isClass(element, name, package) ||
        element.allSupertypes.any((t) => _isClass(t.element, name, package)));

bool _isClass(InterfaceElement element, String name, String package) =>
    element.name == name && isFromPackage(element, package);

bool isFromPackage(Element element, String package) =>
    packageOf(element.library?.uri) == package;

/// The package name in a `package:` [uri], or null for any other uri.
String? packageOf(Uri? uri) =>
    uri != null && uri.isScheme('package') ? uri.pathSegments.first : null;

bool isWidget(Element? element) => inheritsFrom(element, 'Widget', 'flutter');

bool isBuildContext(DartType? type) =>
    type is InterfaceType && _isClass(type.element, 'BuildContext', 'flutter');

/// The class whose constructor receives [argument], if there is one.
InterfaceElement? receivingClass(Argument argument) =>
    switch (argument.correspondingParameter?.enclosingElement) {
      ConstructorElement(:final enclosingElement) => enclosingElement,
      _ => null,
    };
